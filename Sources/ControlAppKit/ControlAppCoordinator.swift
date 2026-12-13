import Foundation
import Observation
import Synchronization

/// Why an edit was rejected.
public enum CoordinatorError: Error, Hashable, Sendable {
    /// The rule or action refers to a context that does not exist.
    case unknownContext
    case unknownRule
    case unknownAction
}

/// One side of a transition for one context: its arrival or its departure.
private struct ContextPhase: Hashable {
    var contextID: UUID
    var phase: TransitionPhase
}

/// A switching outcome as last written to the detailed log; a line is written when it changes. The trigger
/// that caused the evaluation is not part of it, so frequent triggers with the same outcome stay silent.
private struct LoggedSwitchingOutcome: Hashable {
    var decision: SwitchingEngine.Decision
    var confidences: [UUID: Double]
    var threshold: Double
}

/// An action was given up on after `limit` seconds.
private struct ActionWatchdogExpired: Error {
    var limit: TimeInterval
}

/// Whether an action's report lines still arrive in time: closed by the watchdog at the moment it gives
/// up on the action, so a line reported from then on is marked late even before the coordinator resumes.
private final class ReportWindow: Sendable {
    private let closed = Mutex(false)

    var isClosed: Bool { closed.withLock { $0 } }

    func close() {
        closed.withLock { $0 = true }
    }
}

/// Runs work after a delay. Injectable so tests can run scheduled actions deterministically.
@MainActor
public protocol ActionScheduler: AnyObject {
    func schedule(after delay: TimeInterval, _ work: @escaping @MainActor @Sendable () async -> Void)
}

/// `ActionScheduler` backed by sleeping main-actor tasks. Thin adapter, not unit-tested.
@MainActor
public final class TaskActionScheduler: ActionScheduler {
    public init() {}

    public func schedule(after delay: TimeInterval, _ work: @escaping @MainActor @Sendable () async -> Void) {
        Task { @MainActor in
            if delay > 0 {
                try? await Task.sleep(for: .seconds(delay))
            }
            await work()
        }
    }
}

/// Holds edits that are not saved yet (e.g. a value waiting for its commit delay) and saves them on demand.
@MainActor
public protocol PendingEditsCommitting: AnyObject {
    func commitPendingEdits()
}

private struct WeakPendingEdits {
    weak var holder: (any PendingEditsCommitting)?
}

/// Owns the configuration and drives the evaluate → switch → act loop.
///
/// Each `tick()` refreshes the enabled evidence sources, computes per-context confidences, asks the
/// switching engine for the new active set and, on change, schedules departure/arrival actions as
/// planned by `TransitionPlanner`. Actions run strictly one after another; an action that has not started
/// is dropped when a later change makes it moot (see `cancelSupersededActions`), and an action that does
/// not return is given up on after a time limit (see `performWithWatchdog`). Ticks come from a periodic timer and from system triggers (wake,
/// network change, app launch/terminate/activate). Every edit is persisted immediately.
@MainActor
@Observable
public final class ControlAppCoordinator {
    /// Longest time one action may keep the action queue waiting, unless its handler sets its own limit.
    public static let defaultActionTimeout: TimeInterval = 60
    /// Added to a handler's own limit, so the handler gets to stop itself and report why first.
    private static let ownLimitGrace: TimeInterval = 5

    public private(set) var tree: ContextTree
    public private(set) var rules: [Rule]
    public private(set) var actions: [ActionItem]
    public private(set) var settings: Settings
    public private(set) var activeContextIDs: Set<UUID> = []
    /// Latest confidence per context (0...1), for the UI's confidence bars.
    public private(set) var confidences: [UUID: Double] = [:]
    /// Contexts the user forced manually; cleared by the next automatic switch.
    public private(set) var forcedContextIDs: Set<UUID> = []
    /// While true and a context is forced, automatic switching is suspended.
    public var stickForcedContexts = false
    public private(set) var eventLog = EventLog()
    public private(set) var isRunning = false

    @ObservationIgnored public let registry: SourceRegistry
    @ObservationIgnored public let performer: ActionPerformer
    /// Installed applications and display names for stored bundle IDs (pickers, summaries, messages).
    @ObservationIgnored public let applications: ApplicationCatalog
    @ObservationIgnored private let store: ConfigStore
    @ObservationIgnored private let scheduler: any ActionScheduler
    @ObservationIgnored private let timer: any RepeatingTimer
    @ObservationIgnored private let triggers: any TriggerSource
    /// Posts "Switched to …" and "… is available" notifications when `settings.notificationsEnabled`; nil disables them.
    @ObservationIgnored private let notifier: (any SystemControlActuator)?
    @ObservationIgnored private let actionTimeout: TimeInterval
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private var switching = SwitchingEngine()
    /// Planned actions that have not started yet, per scheduled job.
    @ObservationIgnored private var pendingActions: [UUID: [ScheduledAction]] = [:]
    /// Phases of the pending plans that have begun: at least one of the context's actions for that phase
    /// reached its turn. Reset when the phase is planned again.
    @ObservationIgnored private var startedPhases: Set<ContextPhase> = []
    /// Tail of the action queue; each job waits for the one before it.
    @ObservationIgnored private var actionQueue: Task<Void, Never>?
    /// View models with unsaved edits, held weakly; see `commitPendingEdits`.
    @ObservationIgnored private var pendingEditHolders: [WeakPendingEdits] = []
    @ObservationIgnored private var isTicking = false
    @ObservationIgnored private var tickRequested = false
    /// True while a short follow-up tick is scheduled to confirm a smoothing candidate. Coalesces
    /// microphone trigger bursts so they cannot stack follow-ups.
    @ObservationIgnored private var triggerConfirmationPending = false
    /// True when a microphone trigger arrived during a tick and was folded into it (see `tickRequested`).
    /// The tick that absorbed it schedules the follow-up on the trigger's behalf.
    @ObservationIgnored private var microphoneTriggerCoalesced = false
    /// Last source status written to the detailed log, per source; only changes are logged.
    @ObservationIgnored private var loggedSourceStatuses: [SourceID: SourceStatus] = [:]
    /// Last line written to the detailed log per rule; a rule gets a new line when its line changes (its
    /// result, or its label, context or confidence after an edit).
    @ObservationIgnored private var loggedRuleLines: [UUID: String] = [:]
    /// Last switching outcome written to the detailed log; only changes are logged.
    @ObservationIgnored private var loggedSwitchingOutcome: LoggedSwitchingOutcome?
    /// True when the next evaluation starts the detailed log over with a snapshot: on the first evaluation,
    /// after `clearLog()` and when `settings.detailedLog` is turned on. The change memos are reset then.
    @ObservationIgnored private var needsDetailBaseline = true
    /// What the latest request folded into a running evaluation was: a trigger, or nil for a timer tick
    /// (or follow-up). The re-run it causes names that trigger, if any.
    @ObservationIgnored private var foldedTrigger: TriggerEvent?
    /// Triggers already reported as folded into the running evaluation; each gets one line per evaluation.
    @ObservationIgnored private var loggedFoldedTriggers: Set<TriggerEvent> = []

    /// Loads the configuration from `store`. Load problems are written to the event log. On first launch
    /// (no usable settings file) every registered source is enabled and the settings are saved.
    public init(
        store: ConfigStore,
        registry: SourceRegistry,
        performer: ActionPerformer,
        scheduler: any ActionScheduler,
        timer: any RepeatingTimer,
        triggers: any TriggerSource,
        notifier: (any SystemControlActuator)? = nil,
        actionTimeout: TimeInterval = ControlAppCoordinator.defaultActionTimeout,
        now: @escaping @Sendable () -> Date = { Date() },
        applications: ApplicationCatalog = .empty()
    ) {
        let settingsExisted = FileManager.default.fileExists(atPath: store.url(for: .settings).path)
        let result = store.load()
        self.tree = ContextTree(contexts: result.configuration.contexts)
        self.rules = result.configuration.rules
        self.actions = result.configuration.actions
        self.settings = result.configuration.settings
        self.registry = registry
        self.performer = performer
        self.store = store
        self.scheduler = scheduler
        self.timer = timer
        self.triggers = triggers
        self.notifier = notifier
        self.actionTimeout = actionTimeout
        self.now = now
        self.applications = applications

        for error in result.errors {
            let backup = error.backupURL.map { " (original kept as \($0.lastPathComponent))" } ?? ""
            log("Could not read \(error.file.fileName), using defaults\(backup): \(error.message)", level: .error)
        }
        for action in actions where !action.hasValidDelay {
            log("Action \"\(label(for: action))\" has an invalid delay and will not run", level: .warning)
        }
        if !settingsExisted || result.errors.contains(where: { $0.file == .settings }) {
            settings.enabledSources = registry.allSourceIDs
            persist()
        }
        registry.rulesDidChange(rules)
        syncContextSource()
        recomputeConfidences()
    }

    /// The coordinator wired to the real sources, actions, timer and system triggers.
    public static func live(store: ConfigStore = ConfigStore()) -> ControlAppCoordinator {
        let runner = ProcessCommandRunner()
        let systemActuator = MacSystemControlActuator()
        let registry = SourceRegistry(
            sources: SourceRegistry.logicSources(runner: runner) + SourceRegistry.systemSources())
        // One catalog names apps both in the UI and in open/quit failures.
        let applications = ApplicationCatalog.live()
        return ControlAppCoordinator(
            store: store,
            registry: registry,
            performer: .standard(runner: runner, systemActuator: systemActuator,
                                 applicationName: applications.nameResolver),
            scheduler: TaskActionScheduler(),
            timer: TaskRepeatingTimer(),
            triggers: SystemTriggerSource(),
            notifier: systemActuator,
            applications: applications
        )
    }

    public var configuration: Configuration {
        Configuration(contexts: tree.contexts, rules: rules, actions: actions, settings: settings)
    }

    /// Folder holding the configuration files.
    public var configurationDirectory: URL {
        store.directory
    }

    /// The source answering "context is active" rules, if registered.
    public var contextSource: ContextEvidenceSource? {
        registry.source(id: .contextEvidence) as? ContextEvidenceSource
    }

    private var isSticky: Bool {
        stickForcedContexts && !forcedContextIDs.isEmpty
    }

    // MARK: - Lifecycle

    /// Restores the persistent contexts (without arrival actions), starts sources, triggers and the
    /// periodic timer, then evaluates once.
    public func start() async {
        guard !isRunning else { return }
        isRunning = true
        if settings.notificationsEnabled, let notifier {
            // Scheduled rather than awaited so a pending permission prompt does not delay the first tick.
            scheduler.schedule(after: 0) {
                await notifier.requestNotificationAuthorization()
            }
        }
        if settings.restorePersistentContext {
            let restored = settings.persistentContextIDs.filter(tree.contains)
            if !restored.isEmpty {
                activeContextIDs = restored
                contextSource?.activeContextIDs = restored
                log("Restored \(names(restored))")
            }
        }
        registry.start(enabledSources: settings.enabledSources)
        triggers.start { [weak self] event in
            await self?.tick(triggeredBy: event)
        }
        startTimer()
        await tick()
    }

    public func stop() {
        guard isRunning else { return }
        isRunning = false
        triggers.stop()
        timer.stop()
        triggerConfirmationPending = false
        microphoneTriggerCoalesced = false
        registry.stopAll()
    }

    /// Registers `holder` for `commitPendingEdits`. It is not retained.
    public func registerPendingEdits(_ holder: any PendingEditsCommitting) {
        pendingEditHolders.removeAll { $0.holder == nil }
        pendingEditHolders.append(WeakPendingEdits(holder: holder))
    }

    /// Saves every registered holder's unsaved edits now. Call it before the app quits: the window that
    /// owns a view model is usually closed by then, so nothing else would save them.
    public func commitPendingEdits() {
        for entry in pendingEditHolders {
            entry.holder?.commitPendingEdits()
        }
    }

    /// Refreshes sources, recomputes confidences and switches contexts when the switching engine says so.
    /// A tick requested while one is in progress runs once the current one finishes.
    public func tick() async {
        await tick(triggeredBy: nil)
    }

    /// Delay before the follow-up tick that confirms a smoothing candidate seen on a microphone trigger tick.
    static let smoothingConfirmationDelay: TimeInterval = 0.2

    /// A system trigger runs the same evaluation as a timer tick. With smoothing on, one evaluation only
    /// records a candidate; waiting for the next timer tick would delay the switch by up to
    /// `updateInterval`. So a microphone trigger that leaves a smoothing candidate pending schedules one
    /// short follow-up tick instead, also when it arrived during another tick and was folded into it.
    /// Other triggers (app activation fires all the time), timer ticks and the follow-up itself never
    /// schedule one: their candidates are confirmed by the next tick, whatever causes it.
    private func tick(triggeredBy event: TriggerEvent?) async {
        guard !isTicking else {
            tickRequested = true
            foldedTrigger = event
            if let event, loggedFoldedTriggers.insert(event).inserted {
                logDetail("Trigger \"\(Self.triggerName(event))\" arrived during an evaluation; folded into it")
            }
            if event == .microphoneChange {
                microphoneTriggerCoalesced = true
            }
            return
        }
        isTicking = true
        defer { isTicking = false }
        foldedTrigger = nil
        var trigger = event
        repeat {
            tickRequested = false
            loggedFoldedTriggers = []
            await evaluate(triggeredBy: trigger)
            // A re-run is caused by what arrived meanwhile: the latest folded trigger, or a timer tick.
            trigger = foldedTrigger
            foldedTrigger = nil
        } while tickRequested
        let coalesced = microphoneTriggerCoalesced
        microphoneTriggerCoalesced = false
        guard event == .microphoneChange || coalesced, settings.switchSmoothing, !isSticky,
              !switching.pendingActivate.isEmpty || !switching.pendingDeactivate.isEmpty
        else { return }
        scheduleTriggerConfirmation()
    }

    private func evaluate(triggeredBy event: TriggerEvent?) async {
        await registry.refresh(enabledSources: settings.enabledSources)
        if needsDetailBaseline {
            needsDetailBaseline = false
            loggedSourceStatuses = [:]
            loggedRuleLines = [:]
            loggedSwitchingOutcome = nil
            logDetail("Snapshot of enabled sources and rules")
        }
        logSourceStatusChanges()
        confidences = ConfidenceEngine.guesses(rules: rules, isMatch: evaluatingAndLoggingRules(), tree: tree)
        let decision = switching.evaluate(
            guesses: confidences, currentActive: activeContextIDs, settings: settings, isSticky: isSticky)
        logSwitchingOutcome(decision, triggeredBy: event)
        guard decision.changed else { return }
        forcedContextIDs = []
        transition(to: decision.newActive, reason: "Switched to")
    }

    /// Runs the second smoothing evaluation after a short delay. At most one is scheduled at a time.
    private func scheduleTriggerConfirmation() {
        guard !triggerConfirmationPending else { return }
        triggerConfirmationPending = true
        logDetail("Smoothing follow-up evaluation scheduled in \(Self.seconds(Self.smoothingConfirmationDelay)) s")
        scheduler.schedule(after: Self.smoothingConfirmationDelay) { [weak self] in
            guard let self else { return }
            self.triggerConfirmationPending = false
            // stop() cannot cancel a scheduled job, so a follow-up that outlives it does nothing.
            guard self.isRunning else { return }
            await self.tick()
        }
    }

    /// Writes a detailed entry for each enabled source whose status differs from the last one logged. The
    /// first status seen for a source (the snapshot) is written without the previous one. Disabled sources
    /// lose their memo, so they get a fresh line when they are enabled again.
    private func logSourceStatusChanges() {
        loggedSourceStatuses = loggedSourceStatuses.filter { settings.enabledSources.contains($0.key) }
        for source in registry.sources where settings.enabledSources.contains(source.id) {
            let status = source.status
            let previous = loggedSourceStatuses.updateValue(status, forKey: source.id)
            guard previous != status else { continue }
            let was = previous.map { " (was \(Self.statusText($0)))" } ?? ""
            logDetail("Source \"\(source.name)\" status: \(Self.statusText(status))\(was)")
        }
    }

    /// The rule matcher for one evaluation: answers like `SourceRegistry.isMatch` and writes a detailed entry
    /// for each rule whose evaluation differs from the last one logged. Only `evaluate()` uses it, so
    /// confidences recomputed after an edit add no lines. Disabled and removed rules lose their memo in
    /// `pruneRuleLogMemo`, so they get a fresh line when they come back.
    private func evaluatingAndLoggingRules() -> (Rule) -> Bool? {
        let enabledSources = settings.enabledSources
        let display = RuleDisplayText(applications: applications, tree: tree)
        return { [self] rule in
            let evaluation = registry.evaluate(rule, enabledSources: enabledSources)
            logRuleResultChange(rule, evaluation: evaluation, display: display)
            guard case .result(let matched) = evaluation else { return nil }
            return matched
        }
    }

    /// "Rule "Desk" (Monitor, negated, Home, 90%): matches", written when that line differs from the last
    /// one about the rule. The result is the effective one, after `negate`.
    private func logRuleResultChange(_ rule: Rule, evaluation: SourceRegistry.RuleEvaluation, display: RuleDisplayText) {
        let label = display.storedDescription(of: rule) ?? display.summary(type: rule.type, objects: rule.objects)
        var details = [RuleTypeInfo.info(for: rule.type)?.title ?? rule.type.rawValue]
        if rule.negate { details.append("negated") }
        details.append(tree.context(rule.contextID)?.name ?? "unknown context")
        details.append(Self.percent(rule.confidence))
        let result: String
        switch evaluation {
        case .result(let matched): result = matched != rule.negate ? "matches" : "does not match"
        case .unknown(let reason): result = "unknown, " + unknownReasonText(reason, for: rule)
        }
        let line = "Rule \"\(label)\" (\(details.joined(separator: ", "))): \(result)"
        guard loggedRuleLines.updateValue(line, forKey: rule.id) != line else { return }
        logDetail(line)
    }

    /// Why a rule has no result, e.g. "source "Wi-Fi" is turned off".
    private func unknownReasonText(_ reason: SourceRegistry.UnknownReason, for rule: Rule) -> String {
        let source = registry.source(for: rule.type).map { "source \"\($0.name)\"" } ?? "the source"
        switch reason {
        case .noSource: return "no evidence source handles this rule type"
        case .sourceDisabled: return "\(source) is turned off"
        case .noData: return "\(source) has no data"
        case .unauthorized(let text): return "\(source) is not authorized: \(text)"
        case .noObjects: return "the rule has no objects"
        case .noDefiniteAnswer: return "its objects give no definite answer"
        }
    }

    /// Writes the switching outcome when it differs from the last one logged: reason, active set before and
    /// after, target, threshold, confidences, pending smoothing candidates and the trigger, if any.
    private func logSwitchingOutcome(_ decision: SwitchingEngine.Decision, triggeredBy event: TriggerEvent?) {
        let outcome = LoggedSwitchingOutcome(
            decision: decision, confidences: confidences, threshold: settings.minimumConfidence)
        guard outcome != loggedSwitchingOutcome else { return }
        loggedSwitchingOutcome = outcome
        var parts = ["Switching decision: \(Self.reasonText(decision.reason))"]
        parts.append(decision.changed
            ? "active set changed: \(names(activeContextIDs)) → \(names(decision.newActive))"
            : "active set unchanged: \(names(decision.newActive))")
        parts.append("target: \(names(decision.target))")
        parts.append("threshold \(Self.percent(settings.minimumConfidence))")
        let confidenceList = tree.contexts.map { "\($0.name) \(Self.percent(confidences[$0.id] ?? 0))" }
        parts.append("confidences: " + (confidenceList.isEmpty ? "none" : confidenceList.joined(separator: ", ")))
        if !decision.pendingActivate.isEmpty {
            parts.append("pending activation: \(names(decision.pendingActivate))")
        }
        if !decision.pendingDeactivate.isEmpty {
            parts.append("pending deactivation: \(names(decision.pendingDeactivate))")
        }
        if let event {
            parts.append("trigger: \(Self.triggerName(event))")
        }
        logDetail(parts.joined(separator: "; "))
    }

    private static func reasonText(_ reason: SwitchingEngine.Reason) -> String {
        switch reason {
        case .disabled: "switching is off"
        case .sticky: "forced contexts are kept"
        case .emptyTargetDefault: "nothing meets the threshold, default context applied"
        case .emptyTargetKeep: "nothing meets the threshold, active contexts kept"
        case .smoothingPending: "waiting for smoothing to confirm"
        case .applied: "applied"
        case .unchanged: "target already active"
        }
    }

    /// "90%".
    private static func percent(_ value: Double) -> String {
        "\(Int((value * 100).rounded()))%"
    }

    /// "OK", "no data" or "not authorized: <reason>".
    private static func statusText(_ status: SourceStatus) -> String {
        switch status {
        case .ok: "OK"
        case .noData: "no data"
        case .unauthorized(let reason): "not authorized: \(reason)"
        }
    }

    /// The trigger as the detailed log names it, e.g. "network change".
    private static func triggerName(_ event: TriggerEvent) -> String {
        switch event {
        case .wake: "wake"
        case .networkChange: "network change"
        case .applicationLaunched: "application launched"
        case .applicationTerminated: "application terminated"
        case .applicationActivated: "application activated"
        case .microphoneChange: "microphone change"
        }
    }

    private func startTimer() {
        timer.start(interval: settings.updateInterval) { [weak self] in
            await self?.tick()
        }
    }

    // MARK: - Manual control

    /// Makes `contextID` the only active context, running departure and arrival actions.
    public func forceContext(_ contextID: UUID) {
        guard tree.contains(contextID) else {
            log("Cannot force unknown context \(contextID.uuidString)", level: .warning)
            return
        }
        forcedContextIDs = [contextID]
        switching.reset()
        if activeContextIDs != [contextID] {
            transition(to: [contextID], reason: "Forced")
        }
    }

    public func setSwitchingEnabled(_ enabled: Bool) {
        guard settings.enableSwitching != enabled else { return }
        settings.enableSwitching = enabled
        switching.reset()
        persist()
        log(enabled ? "Switching enabled" : "Switching disabled")
    }

    /// Scans for nearby Wi-Fi networks so rule suggestions can offer them.
    public func scanNearbyNetworks() async {
        guard let wifi = registry.source(id: .wifi) as? WiFiSource else { return }
        await wifi.scanNearby()
    }

    /// Empties the event log and, while running, starts an evaluation that writes a new detailed snapshot.
    public func clearLog() {
        eventLog.clear()
        requestDetailBaseline()
    }

    /// Makes the next evaluation start the detailed log over with a snapshot and, while running, schedules
    /// that evaluation now rather than waiting up to `updateInterval` for the timer.
    private func requestDetailBaseline() {
        needsDetailBaseline = true
        guard isRunning else { return }
        scheduler.schedule(after: 0) { [weak self] in
            // stop() cannot cancel a scheduled job, so one that outlives it does nothing.
            guard let self, self.isRunning else { return }
            await self.tick()
        }
    }

    // MARK: - Settings

    /// Replaces the preferences. `persistentContextIDs` is owned by the coordinator and kept as is.
    public func updateSettings(_ newSettings: Settings) {
        let old = settings
        settings = newSettings
        settings.persistentContextIDs = old.persistentContextIDs
        if isRunning, settings.enabledSources != old.enabledSources {
            registry.start(enabledSources: settings.enabledSources)
        }
        if isRunning, settings.updateInterval != old.updateInterval {
            startTimer()
        }
        if settings.enableSwitching != old.enableSwitching
            || settings.allowMultipleActiveContexts != old.allowMultipleActiveContexts {
            switching.reset()
        }
        if settings.detailedLog, !old.detailedLog {
            requestDetailBaseline()
        }
        recomputeConfidences()
        persist()
    }

    // MARK: - Contexts

    public func addContext(_ item: ContextItem) throws {
        try tree.add(item)
        contextsDidChange()
    }

    /// Updates name, color and (cycle-checked) parent. A new parent is handled as in `reparentContext`.
    public func updateContext(_ item: ContextItem) throws {
        let oldTree = tree
        try tree.update(item)
        ancestorsDidChange(from: oldTree)
        contextsDidChange()
    }

    /// Moves the context under `parentID` (cycle-checked). When that changes the ancestors of an active
    /// context, the departure actions of the ancestors left and the arrival actions of the ancestors
    /// entered run as in any other transition; the active set itself stays as it is.
    public func reparentContext(_ contextID: UUID, to parentID: UUID?) throws {
        let oldTree = tree
        try tree.reparent(contextID, to: parentID)
        ancestorsDidChange(from: oldTree)
        contextsDidChange()
    }

    /// Removes the context and its subtree, plus every rule and action on them, and clears them from the
    /// default, persistent, active and forced sets. "Context is active" rules lose the objects referring
    /// to them and go only when no object is left (see `rulesAfterRemoving`). No actions run, and pending
    /// actions of the removed contexts are dropped. Returns the removed IDs.
    @discardableResult
    public func removeContext(_ contextID: UUID) -> [UUID] {
        let removed = tree.remove(contextID)
        guard !removed.isEmpty else { return [] }
        let removedSet = Set(removed)

        rules = Self.rulesAfterRemoving(contexts: removedSet, from: rules).kept
        actions.removeAll { removedSet.contains($0.contextID) }
        if let defaultID = settings.defaultContextID, removedSet.contains(defaultID) {
            settings.defaultContextID = nil
        }
        settings.persistentContextIDs.subtract(removedSet)
        forcedContextIDs.subtract(removedSet)
        activeContextIDs.subtract(removedSet)
        contextSource?.activeContextIDs = activeContextIDs
        switching.reset()
        cancelSupersededActions()
        registry.rulesDidChange(rules)
        pruneRuleLogMemo()
        log("Removed \(removed.count) context(s)")
        contextsDidChange()
        return removed
    }

    /// `rules` once the contexts in `removed` are gone: rules on them are dropped; "context is active" rules
    /// lose the objects referring to them and are dropped only when that leaves no object (a rule that had
    /// none to begin with is kept). `removedCount` is the number of dropped rules; `trimmedCount` the number of
    /// kept rules that lost some of their objects.
    nonisolated static func rulesAfterRemoving(
        contexts removed: Set<UUID>, from rules: [Rule]
    ) -> (kept: [Rule], removedCount: Int, trimmedCount: Int) {
        var kept: [Rule] = []
        var trimmedCount = 0
        for var rule in rules where !removed.contains(rule.contextID) {
            if rule.type == .contextActive {
                let remaining = rule.objects.filter { object in
                    guard let text = object["context"], let referenced = UUID(uuidString: text) else { return true }
                    return !removed.contains(referenced)
                }
                if remaining.isEmpty, !rule.objects.isEmpty { continue }
                if remaining.count < rule.objects.count { trimmedCount += 1 }
                rule.objects = remaining
            }
            kept.append(rule)
        }
        return (kept, rules.count - kept.count, trimmedCount)
    }

    /// Runs the transition implied by an edit of the tree: ancestors of active contexts that are no longer
    /// ancestors are left (walking the tree as it was), new ancestors are entered (walking the new tree).
    private func ancestorsDidChange(from oldTree: ContextTree) {
        let oldClosure = oldTree.closure(activeContextIDs)
        let newClosure = tree.closure(activeContextIDs)
        guard oldClosure != newClosure else { return }
        let left = oldClosure.subtracting(newClosure)
        let entered = newClosure.subtracting(oldClosure)
        let undone = cancelSupersededActions()
        log("Context moved: left \(names(left)), entered \(names(entered))")
        scheduleTransition(
            leaving: left.subtracting(undone.arrivals), in: oldTree,
            entering: entered.subtracting(undone.departures), in: tree)
    }

    private func contextsDidChange() {
        syncContextSource()
        recomputeConfidences()
        persist()
    }

    // MARK: - Rules

    public func addRule(_ rule: Rule) throws {
        guard tree.contains(rule.contextID) else { throw CoordinatorError.unknownContext }
        rules.append(rule)
        rulesDidChange()
    }

    public func updateRule(_ rule: Rule) throws {
        guard let index = rules.firstIndex(where: { $0.id == rule.id }) else { throw CoordinatorError.unknownRule }
        guard tree.contains(rule.contextID) else { throw CoordinatorError.unknownContext }
        rules[index] = rule
        rulesDidChange()
    }

    public func removeRule(_ ruleID: UUID) {
        guard rules.contains(where: { $0.id == ruleID }) else { return }
        rules.removeAll { $0.id == ruleID }
        rulesDidChange()
    }

    private func rulesDidChange() {
        registry.rulesDidChange(rules)
        pruneRuleLogMemo()
        recomputeConfidences()
        persist()
    }

    /// Forgets the logged lines of removed and disabled rules, so such a rule gets a fresh line when it comes
    /// back (added again with the same ID, or enabled again) even when no evaluation ran in between.
    private func pruneRuleLogMemo() {
        let ids = Set(rules.filter(\.enabled).map(\.id))
        loggedRuleLines = loggedRuleLines.filter { ids.contains($0.key) }
    }

    // MARK: - Actions

    public func addAction(_ action: ActionItem) throws {
        guard tree.contains(action.contextID) else { throw CoordinatorError.unknownContext }
        actions.append(action)
        persist()
    }

    public func updateAction(_ action: ActionItem) throws {
        guard let index = actions.firstIndex(where: { $0.id == action.id }) else {
            throw CoordinatorError.unknownAction
        }
        guard tree.contains(action.contextID) else { throw CoordinatorError.unknownContext }
        actions[index] = action
        persist()
    }

    public func removeAction(_ actionID: UUID) {
        guard actions.contains(where: { $0.id == actionID }) else { return }
        actions.removeAll { $0.id == actionID }
        persist()
    }

    // MARK: - Internals

    /// Sets the active set, persists it and schedules the planned departure/arrival actions. A context
    /// whose pending arrival this change undoes before it began is not departed from, and one whose
    /// pending departure it undoes is not arrived at: bouncing away and back runs nothing.
    private func transition(to newActive: Set<UUID>, reason: String) {
        let oldClosure = tree.closure(activeContextIDs)
        let newClosure = tree.closure(newActive)
        activeContextIDs = newActive
        contextSource?.activeContextIDs = newActive
        settings.persistentContextIDs = newActive
        persist()
        log("\(reason) \(names(newActive))")
        let undone = cancelSupersededActions()
        scheduleTransition(
            leaving: oldClosure.subtracting(newClosure).subtracting(undone.arrivals), in: tree,
            entering: newClosure.subtracting(oldClosure).subtracting(undone.departures), in: tree)
        notifySwitch(to: newActive)
    }

    /// Posts "Switched to <names>" when notifications are enabled; failures go to the event log.
    private func notifySwitch(to newActive: Set<UUID>) {
        postNotification("Switched to \(names(newActive))")
    }

    /// Posts "ControlApp <version> is available" (marked with `UpdateNotification.category`) when notifications
    /// are enabled; failures go to the event log.
    public func notifyUpdateAvailable(version: String) {
        postNotification("ControlApp \(version) is available", category: UpdateNotification.category)
    }

    private func postNotification(_ body: String, category: String? = nil) {
        guard settings.notificationsEnabled, let notifier else { return }
        scheduler.schedule(after: 0) { [weak self] in
            do {
                try await notifier.postNotification(title: "ControlApp", body: body, category: category)
            } catch {
                self?.log("Could not post notification: \(error)", level: .warning)
            }
        }
    }

    /// Plans leaving and entering the given contexts (see `TransitionPlanner`), writes the plan to the
    /// detailed log, including the actions of those contexts that it leaves out, and schedules it.
    private func scheduleTransition(
        leaving: Set<UUID>, in oldTree: ContextTree, entering: Set<UUID>, in newTree: ContextTree
    ) {
        let plan = TransitionPlanner.plan(
            leaving: leaving, in: oldTree, entering: entering, in: newTree, actions: actions)
        if !leaving.isEmpty || !entering.isEmpty {
            logDetail("Transition plan: leaving \(names(leaving, in: oldTree)); entering "
                + "\(names(entering, in: newTree)); \(plan.count) action(s) planned")
        }
        schedule(plan)
        logUnplannedActions(of: leaving, in: oldTree, phase: .departure)
        logUnplannedActions(of: entering, in: newTree, phase: .arrival)
    }

    /// Writes a detailed line for every action of `contexts` (in tree order) that does not fire in `phase`,
    /// with the reason. Invalid delays also get a normal warning at load time; this line is worded differently.
    private func logUnplannedActions(of contexts: Set<UUID>, in tree: ContextTree, phase: TransitionPhase) {
        for context in tree.contexts where contexts.contains(context.id) {
            for action in actions where action.contextID == context.id && !action.fires(in: phase) {
                let reason: String
                if !action.enabled {
                    reason = "it is disabled"
                } else if !action.hasValidDelay {
                    reason = "its delay is outside 0 s to \(Self.seconds(ActionItem.maximumDelay)) s"
                } else {
                    reason = "it runs on \(phase == .arrival ? "departure" : "arrival") only"
                }
                logDetail("Action \"\(label(for: action))\" (\(context.name)) not planned for "
                    + "\(Self.phaseName(phase)): \(reason)")
            }
        }
    }

    /// Schedules one job per distinct fire time. Jobs queue up behind each other and a job performs its
    /// actions in planned order, so an action starts at its fire time or once every earlier action has
    /// finished, whichever is later: departures always finish before arrivals start.
    private func schedule(_ plan: [ScheduledAction]) {
        var jobs: [TimeInterval: (id: UUID, items: [ScheduledAction])] = [:]
        for item in plan {
            let jobID = jobs[item.fireAfter]?.id ?? UUID()
            jobs[item.fireAfter, default: (jobID, [])].items.append(item)
            startedPhases.remove(ContextPhase(contextID: item.action.contextID, phase: item.phase))
            logDetail("Planned \(Self.phaseName(item.phase)) action \"\(label(for: item.action))\" "
                + "(\(contextName(item.action.contextID))), fires in \(Self.seconds(item.fireAfter)) s "
                + "(job \(Self.jobTag(jobID)))")
        }
        for (delay, job) in jobs.sorted(by: { $0.key < $1.key }) {
            pendingActions[job.id] = job.items
            scheduler.schedule(after: delay) { [weak self] in
                await self?.runJob(job.id)
            }
        }
    }

    /// Appends the job to the action queue and waits until it has run.
    private func runJob(_ jobID: UUID) async {
        let previous = actionQueue
        let task = Task { @MainActor [weak self] in
            await previous?.value
            await self?.performPendingActions(of: jobID)
        }
        actionQueue = task
        await task.value
    }

    /// Performs what is left of the job, re-reading the pending list before each action so that actions
    /// dropped while an earlier one was running are not performed. The action itself is looked up again
    /// when its turn comes: it runs as it is configured now, and not at all when it was removed, disabled
    /// or moved to another context or phase since it was planned.
    private func performPendingActions(of jobID: UUID) async {
        while let item = pendingActions[jobID]?.first {
            pendingActions[jobID]?.removeFirst()
            startedPhases.insert(ContextPhase(contextID: item.action.contextID, phase: item.phase))
            let phase = item.phase == .arrival ? "Arrival" : "Departure"
            guard let action = actions.first(where: { $0.id == item.action.id }),
                  action.contextID == item.action.contextID, action.fires(in: item.phase) else {
                log("\(phase) action \"\(label(for: item.action))\" skipped: "
                    + "it was removed, disabled or changed after it was planned")
                continue
            }
            let label = self.label(for: action)
            let detailName = "\(phase) action \"\(label)\" (\(contextName(action.contextID)))"
            logDetail("\(detailName) started (job \(Self.jobTag(jobID)))")
            let started = now()
            // Lines the handler reports are logged at once, so those before a failure or timeout are kept.
            // Work the watchdog gave up on may still report; such lines are marked as late.
            let window = ReportWindow()
            let report: ActionReport = { [weak self] line in
                let late = window.isClosed ? " (reported after the action was given up on)" : ""
                self?.logDetail("\(detailName): \(line)\(late)")
            }
            do {
                try await performWithWatchdog(action, window: window, report: report)
                log("\(phase) action \"\(label)\" performed")
            } catch let expiry as ActionWatchdogExpired {
                log("\(phase) action \"\(label)\" did not finish within \(Self.seconds(expiry.limit)) s; "
                    + "continuing without it", level: .error)
            } catch {
                log("\(phase) action \"\(label)\" failed: \(ActionDisplayText.message(for: error))", level: .error)
            }
            logDetail("\(detailName) took \(String(format: "%.2f", now().timeIntervalSince(started))) s")
        }
        pendingActions[jobID] = nil
    }

    /// Performs `action`, but stops waiting once its time limit has passed, so that an action that never
    /// returns (an app that does not answer, a system prompt nobody answers) cannot hold up every later
    /// action. The limit is `actionTimeout`, or the handler's own limit plus a grace period when that is
    /// longer: handlers that stop themselves (scripts, speech) get to do so first.
    private func performWithWatchdog(
        _ action: ActionItem, window: ReportWindow, report: @escaping ActionReport
    ) async throws {
        let limit = performer.timeLimit(for: action)
            .map { max(actionTimeout, $0 + Self.ownLimitGrace) } ?? actionTimeout
        do {
            try await withTimeout(limit, onExpiry: { window.close() }) { [performer] in
                try await performer.perform(action, report: report)
            }
        } catch is TimeoutExpired {
            throw ActionWatchdogExpired(limit: limit)
        }
    }

    /// Drops planned actions that have not started and no longer fit the current state: arrivals of
    /// contexts that are not active any more (or were removed) and departures of contexts that are active
    /// again. Pending actions of contexts whose state did not change are kept.
    ///
    /// Returns the contexts whose arrival, respectively departure, was dropped before any of its actions
    /// had its turn. For the actions such a context was never entered (or never left), so the caller
    /// leaves it out of the departures (or arrivals) of the plan it makes next.
    @discardableResult
    private func cancelSupersededActions() -> (arrivals: Set<UUID>, departures: Set<UUID>) {
        let activeClosure = tree.closure(activeContextIDs)
        var dropped = 0
        var droppedPhases: Set<ContextPhase> = []
        var droppedDetails: [String] = []
        for (jobID, items) in pendingActions {
            let kept = items.filter { item in
                guard tree.contains(item.action.contextID) else { return false }
                let isActive = activeClosure.contains(item.action.contextID)
                return item.phase == .arrival ? isActive : !isActive
            }
            dropped += items.count - kept.count
            for item in items where !kept.contains(item) {
                droppedPhases.insert(ContextPhase(contextID: item.action.contextID, phase: item.phase))
                droppedDetails.append(droppedDetail(item))
            }
            pendingActions[jobID] = kept
        }
        if dropped > 0 {
            log("Dropped \(dropped) pending action(s) superseded by this change")
        }
        droppedDetails.forEach { logDetail($0) }
        // Whether an action is dropped depends only on its context and phase, so a dropped phase has no
        // pending action left: it is undone entirely unless it had begun.
        let undone = droppedPhases.subtracting(startedPhases)
        startedPhases.subtract(droppedPhases)
        return (
            arrivals: Set(undone.filter { $0.phase == .arrival }.map(\.contextID)),
            departures: Set(undone.filter { $0.phase == .departure }.map(\.contextID))
        )
    }

    /// Why `cancelSupersededActions` dropped `item`, as a detailed log line.
    private func droppedDetail(_ item: ScheduledAction) -> String {
        let prefix = "Dropped pending \(Self.phaseName(item.phase)) action \"\(label(for: item.action))\""
        guard tree.contains(item.action.contextID) else { return "\(prefix): its context was removed" }
        let name = contextName(item.action.contextID)
        let reason = item.phase == .arrival ? "\(name) is no longer active" : "\(name) is active again"
        return "\(prefix) (\(name)): \(reason)"
    }

    /// "arrival" or "departure".
    private static func phaseName(_ phase: TransitionPhase) -> String {
        phase == .arrival ? "arrival" : "departure"
    }

    /// Short job identifier for the detailed log: the first eight characters of its UUID.
    private static func jobTag(_ jobID: UUID) -> String {
        String(jobID.uuidString.prefix(8))
    }

    /// "60" or "0.5": whole seconds without a fraction.
    private static func seconds(_ value: TimeInterval) -> String {
        value == value.rounded() && value < 1e15 ? String(Int(value)) : String(value)
    }

    /// The action as the actions table names it: its description, else its generated summary (apps by name).
    private func label(for action: ActionItem) -> String {
        ActionDisplayText(applications: applications).label(for: action)
    }

    private func recomputeConfidences() {
        confidences = ConfidenceEngine.guesses(
            rules: rules, isMatch: registry.isMatch(enabledSources: settings.enabledSources), tree: tree)
    }

    private func syncContextSource() {
        contextSource?.contexts = tree.contexts
        contextSource?.activeContextIDs = activeContextIDs
    }

    private func persist() {
        do {
            try store.save(configuration)
        } catch {
            log("Could not save configuration: \(error.localizedDescription)", level: .error)
        }
    }

    /// Appends an entry to the event log, stamped with the coordinator's clock.
    public func log(_ message: String, level: LogLevel = .info) {
        eventLog.append(message, level: level, date: now())
    }

    /// Appends a verbose trace entry, stamped with the coordinator's clock. Always recorded; the
    /// Advanced pane decides whether detailed entries are shown.
    public func logDetail(_ message: String, level: LogLevel = .info) {
        eventLog.append(message, level: level, detailed: true, date: now())
    }

    /// "Home, Work" in tree order (of `tree`, else the current tree); "no context" when empty.
    private func names(_ ids: Set<UUID>, in tree: ContextTree? = nil) -> String {
        let list = (tree ?? self.tree).contexts.filter { ids.contains($0.id) }.map(\.name)
        return list.isEmpty ? "no context" : list.joined(separator: ", ")
    }

    /// The context's name; "removed context" when it is not in the tree.
    private func contextName(_ id: UUID) -> String {
        tree.contexts.first { $0.id == id }?.name ?? "removed context"
    }
}
