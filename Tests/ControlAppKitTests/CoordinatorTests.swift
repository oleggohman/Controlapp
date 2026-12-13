import Foundation
import Testing
@testable import ControlAppKit

// MARK: - Fakes

/// Matches rules whose `key` parameter is in `matchingKeys`; counts refreshes.
@MainActor
final class KeyedSource: EvidenceSource {
    nonisolated static let ruleType: RuleType = "keyed"

    let id: SourceID = "keyed"
    let name = "Keyed"
    let ruleTypes: [RuleType] = [KeyedSource.ruleType]
    var status: SourceStatus = .ok
    var matchingKeys: Set<String> = []
    var refreshCount = 0
    var running = false
    var lastRules: [Rule] = []

    func start() { running = true }
    func stop() { running = false }
    func refresh() async { refreshCount += 1 }
    func rulesDidChange(_ rules: [Rule]) { lastRules = rules }

    func matches(object: [String: String], type: RuleType) -> Bool? {
        guard let key = object["key"] else { return nil }
        return matchingKeys.contains(key)
    }
}

/// Matches rules whose `key` parameter was in `matchingKeys` when the last refresh began, like a source
/// that reads the environment at the start of a slow refresh. With `holdNextRefresh` the next refresh
/// does not return until `release()`.
@MainActor
final class GatedSource: EvidenceSource {
    nonisolated static let ruleType: RuleType = "gated"

    let id: SourceID = "gated"
    let name = "Gated"
    let ruleTypes: [RuleType] = [GatedSource.ruleType]
    var status: SourceStatus = .ok
    var matchingKeys: Set<String> = []
    var holdNextRefresh = false
    private var snapshot: Set<String> = []
    private var gate: CheckedContinuation<Void, Never>?

    /// True while a refresh waits for `release()`.
    var isHolding: Bool { gate != nil }

    func refresh() async {
        snapshot = matchingKeys
        guard holdNextRefresh else { return }
        holdNextRefresh = false
        await withCheckedContinuation { gate = $0 }
    }

    /// Lets the held refresh return.
    func release() {
        gate?.resume()
        gate = nil
    }

    func matches(object: [String: String], type: RuleType) -> Bool? {
        guard let key = object["key"] else { return nil }
        return snapshot.contains(key)
    }
}

/// Records the `name` parameter of every performed action; fails when `fail` is set. With `slow` it
/// records "<name>:start", waits briefly and only then records the name. With `hang` it records
/// "<name>:start" and does not return until `releaseHung()`. `limit` is reported as the handler's own
/// time limit.
final class RecordingActionHandler: ActionHandler, @unchecked Sendable {
    static let type: ActionType = "record"

    let type: ActionType = RecordingActionHandler.type
    let name = "Record"
    private let lock = NSLock()
    private var _performed: [String] = []
    private var _released = false

    var performed: [String] { lock.withLock { _performed } }

    /// Lets every hung action return.
    func releaseHung() { lock.withLock { _released = true } }

    func timeLimit(_ objects: [[String: String]]) -> TimeInterval? {
        objects.first?["limit"].flatMap(TimeInterval.init)
    }

    func validate(_ objects: [[String: String]]) throws {
        _ = try (objects.first ?? [:]).requiredParameter("name")
    }

    func perform(_ objects: [[String: String]]) async throws {
        let parameter = objects.first ?? [:]
        let name = try parameter.requiredParameter("name")
        if parameter["hang"] != nil {
            lock.withLock { _performed.append("\(name):start") }
            // Deliberately ignores cancellation, like a system call that never answers.
            while !lock.withLock({ _released }) {
                try? await Task.sleep(for: .milliseconds(5))
                await Task.yield()
            }
            return
        }
        if parameter["slow"] != nil {
            lock.withLock { _performed.append("\(name):start") }
            try? await Task.sleep(for: .milliseconds(50))
        }
        lock.withLock { _performed.append(name) }
        if parameter["fail"] != nil { throw ActionError.failed("boom") }
    }
}

/// Reports "before", then hangs (ignoring cancellation) until `releaseHung()`, then reports "after".
final class HangingDiagnosticsHandler: ActionHandler, @unchecked Sendable {
    static let type: ActionType = "diagnose"

    let type: ActionType = HangingDiagnosticsHandler.type
    let name = "Diagnose"
    private let lock = NSLock()
    private var _released = false

    func releaseHung() { lock.withLock { _released = true } }

    func validate(_ objects: [[String: String]]) throws {}

    func perform(_ objects: [[String: String]]) async throws {
        try await perform(objects, report: { _ in })
    }

    func perform(_ objects: [[String: String]], report: @escaping ActionReport) async throws {
        await report("before")
        while !lock.withLock({ _released }) {
            try? await Task.sleep(for: .milliseconds(5))
            await Task.yield()
        }
        await report("after")
    }
}

/// A clock that moves only when told to; shared between the coordinator and handlers.
final class SteppingClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current = Date(timeIntervalSince1970: 1_000_000)

    var now: Date { lock.withLock { current } }

    func advance(by seconds: TimeInterval) {
        lock.withLock { current += seconds }
    }
}

/// Moves `clock` forward by `seconds` while it performs, like an action that takes that long.
final class ClockAdvancingHandler: ActionHandler, @unchecked Sendable {
    static let type: ActionType = "advanceClock"

    let type: ActionType = ClockAdvancingHandler.type
    let name = "Advance clock"
    let clock: SteppingClock
    let seconds: TimeInterval

    init(clock: SteppingClock, seconds: TimeInterval) {
        self.clock = clock
        self.seconds = seconds
    }

    func validate(_ objects: [[String: String]]) throws {}

    func perform(_ objects: [[String: String]]) async throws {
        clock.advance(by: seconds)
    }
}

/// Holds scheduled work until the test runs it or advances the fake clock; jobs run in fire-time order
/// (ties keep scheduling order).
@MainActor
final class ManualScheduler: ActionScheduler {
    private var jobs: [(fireAt: TimeInterval, work: @MainActor @Sendable () async -> Void)] = []
    private(set) var history: [TimeInterval] = []
    /// Seconds on the fake clock.
    private(set) var now: TimeInterval = 0

    func schedule(after delay: TimeInterval, _ work: @escaping @MainActor @Sendable () async -> Void) {
        jobs.append((now + delay, work))
        history.append(delay)
    }

    private func popNext(dueBy deadline: TimeInterval) -> (fireAt: TimeInterval, work: @MainActor @Sendable () async -> Void)? {
        let due = jobs.enumerated().filter { $0.element.fireAt <= deadline }
        guard let next = due.min(by: { $0.element.fireAt < $1.element.fireAt }) else { return nil }
        return jobs.remove(at: next.offset)
    }

    /// Moves the clock forward by `interval`, running every job that comes due on the way, one after another.
    func advance(by interval: TimeInterval) async {
        let deadline = now + interval
        while let job = popNext(dueBy: deadline) {
            now = max(now, job.fireAt)
            await job.work()
        }
        now = deadline
    }

    /// Runs every pending job, one after another.
    func runAll() async {
        while let job = popNext(dueBy: .infinity) {
            now = max(now, job.fireAt)
            await job.work()
        }
    }

    /// Starts every pending job in fire-time order without waiting for earlier ones, then waits for all of
    /// them: what a real scheduler does when an action outlasts the gap to the next fire time.
    func runAllConcurrently() async {
        var tasks: [Task<Void, Never>] = []
        while let job = popNext(dueBy: .infinity) {
            tasks.append(Task { @MainActor in await job.work() })
        }
        for task in tasks {
            await task.value
        }
    }
}

@MainActor
final class FakeTimer: RepeatingTimer {
    private(set) var interval: TimeInterval?
    private var handler: (@MainActor () async -> Void)?

    func start(interval: TimeInterval, _ handler: @escaping @MainActor () async -> Void) {
        self.interval = interval
        self.handler = handler
    }

    func stop() {
        interval = nil
        handler = nil
    }

    func fire() async {
        await handler?()
    }
}

@MainActor
final class FakeTriggers: TriggerSource {
    private var handler: (@MainActor (TriggerEvent) async -> Void)?
    var isRunning: Bool { handler != nil }

    func start(_ handler: @escaping @MainActor (TriggerEvent) async -> Void) {
        self.handler = handler
    }

    func stop() {
        handler = nil
    }

    func fire(_ event: TriggerEvent) async {
        await handler?(event)
    }
}

/// Records posted notifications and authorization requests; other system controls do nothing.
final class RecordingNotifier: SystemControlActuator, @unchecked Sendable {
    private let lock = NSLock()
    private var _posted: [(title: String, body: String, category: String?)] = []
    private var _authorizationRequests = 0

    var posted: [(title: String, body: String, category: String?)] { lock.withLock { _posted } }
    var authorizationRequests: Int { lock.withLock { _authorizationRequests } }

    func speak(_ text: String) async throws {}
    func isOutputMuted() async throws -> Bool { false }
    func setOutputMuted(_ muted: Bool) async throws {}
    func setDesktopImage(_ url: URL) async throws {}
    func setWiFiPower(_ on: Bool) async throws {}

    func postNotification(title: String, body: String) async throws {
        try await postNotification(title: title, body: body, category: nil)
    }

    func postNotification(title: String, body: String, category: String?) async throws {
        lock.withLock { _posted.append((title, body, category)) }
    }

    func requestNotificationAuthorization() async {
        lock.withLock { _authorizationRequests += 1 }
    }
}

// MARK: - Harness

/// A coordinator wired to fakes and a fresh temp config directory.
@MainActor
final class CoordinatorHarness {
    let directory: URL
    let source = KeyedSource()
    let contextSource = ContextEvidenceSource()
    let handler = RecordingActionHandler()
    let scheduler = ManualScheduler()
    let timer = FakeTimer()
    let triggers = FakeTriggers()
    let notifier: RecordingNotifier?
    let actionTimeout: TimeInterval
    /// Registered after `handler` (real handlers wired to fakes).
    let extraHandlers: [any ActionHandler]
    /// Registered after `source` and `contextSource`.
    let extraSources: [any EvidenceSource]
    let now: @Sendable () -> Date
    private(set) var coordinator: ControlAppCoordinator!

    var store: ConfigStore { ConfigStore(directory: directory) }

    /// `configuration` is written to disk first (when given) so the coordinator loads it.
    init(
        configuration: Configuration? = nil, notifier: RecordingNotifier? = nil,
        actionTimeout: TimeInterval = ControlAppCoordinator.defaultActionTimeout,
        extraHandlers: [any ActionHandler] = [],
        extraSources: [any EvidenceSource] = [],
        now: @escaping @Sendable () -> Date = { Date() }
    ) throws {
        self.notifier = notifier
        self.now = now
        self.actionTimeout = actionTimeout
        self.extraHandlers = extraHandlers
        self.extraSources = extraSources
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("CoordinatorTests-\(UUID().uuidString)", isDirectory: true)
        if let configuration {
            try ConfigStore(directory: directory).save(configuration)
        }
        makeCoordinator()
    }

    func makeCoordinator() {
        coordinator = ControlAppCoordinator(
            store: store,
            registry: SourceRegistry(sources: [source, contextSource] + extraSources),
            performer: ActionPerformer(handlers: [handler] + extraHandlers),
            scheduler: scheduler,
            timer: timer,
            triggers: triggers,
            notifier: notifier,
            actionTimeout: actionTimeout,
            now: now
        )
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }
}

private func keyedRule(_ key: String, _ contextID: UUID, confidence: Double = 0.9) -> Rule {
    Rule(type: KeyedSource.ruleType, objects: [["key": key]], contextID: contextID, confidence: confidence)
}

private func record(
    _ name: String, _ contextID: UUID, when: ActionWhen = .arrival, delay: TimeInterval = 0, fail: Bool = false,
    slow: Bool = false, hang: Bool = false, limit: TimeInterval? = nil
) -> ActionItem {
    var parameter = ["name": name]
    if fail { parameter["fail"] = "1" }
    if slow { parameter["slow"] = "1" }
    if hang { parameter["hang"] = "1" }
    if let limit { parameter["limit"] = String(limit) }
    return ActionItem(type: RecordingActionHandler.type, objects: [parameter], contextID: contextID,
                      when: when, delay: delay)
}

/// Settings with every test source enabled and smoothing off unless stated otherwise.
private func testSettings(smoothing: Bool = false) -> Settings {
    var settings = Settings()
    settings.enabledSources = ["keyed", .contextEvidence]
    settings.switchSmoothing = smoothing
    return settings
}

// MARK: - Tests

@Suite("Coordinator")
@MainActor
struct CoordinatorTests {
    let home = ContextItem(name: "Home")
    let work = ContextItem(name: "Work")

    @Test("tick computes guesses, switches and runs actions in planned order with timings")
    func tickSwitchesAndRunsActions() async throws {
        var settings = testSettings()
        settings.persistentContextIDs = [home.id]
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home, work],
            rules: [keyedRule("office", work.id)],
            actions: [
                record("workIn1", work.id, delay: 1),
                record("homeOut0", home.id, when: .departure),
                record("homeOut2", home.id, when: .departure, delay: 2),
                record("workIn0", work.id),
            ],
            settings: settings
        ))
        let coordinator = harness.coordinator!
        await coordinator.start()
        #expect(coordinator.activeContextIDs == [home.id])

        harness.source.matchingKeys = ["office"]
        await coordinator.tick()

        #expect(coordinator.activeContextIDs == [work.id])
        #expect(abs((coordinator.confidences[work.id] ?? 0) - 0.9) < 1e-9)
        #expect(coordinator.confidences[home.id] == 0)
        // Departures at their own delay; arrivals after the largest departure delay (2).
        #expect(Set(harness.scheduler.history) == [0, 2, 3])
        await harness.scheduler.runAll()
        #expect(harness.handler.performed == ["homeOut0", "homeOut2", "workIn0", "workIn1"])
        // The new active set is persisted.
        #expect(harness.store.load().configuration.settings.persistentContextIDs == [work.id])
        // Context evidence sees the new active set.
        #expect(harness.contextSource.activeContextIDs == [work.id])
    }

    @Test("the application catalog is reachable; the default one is inert, an injected one is used")
    func applicationCatalog() async throws {
        let harness = try CoordinatorHarness()
        await harness.coordinator.applications.refresh()
        #expect(harness.coordinator.applications.index.apps.isEmpty)

        let zoom = InstalledApplication(bundleID: "us.zoom.xos", name: "Zoom",
                                        url: URL(fileURLWithPath: "/Applications/zoom.us.app"))
        let catalog = ApplicationCatalog(enumerator: FixedApplicationEnumerator([zoom]),
                                         lookup: FixedApplicationLookup())
        let coordinator = ControlAppCoordinator(
            store: harness.store, registry: SourceRegistry(sources: []), performer: ActionPerformer(handlers: []),
            scheduler: ManualScheduler(), timer: FakeTimer(), triggers: FakeTriggers(), applications: catalog)
        #expect(coordinator.applications === catalog)
        await coordinator.applications.refresh()
        #expect(coordinator.applications.displayName(bundleID: "us.zoom.xos", storedName: nil) == "Zoom")
    }

    @Test("smoothing needs two consecutive ticks")
    func smoothing() async throws {
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], rules: [keyedRule("k", home.id)], settings: testSettings(smoothing: true)))
        let coordinator = harness.coordinator!
        harness.source.matchingKeys = ["k"]
        await coordinator.start()
        #expect(coordinator.activeContextIDs.isEmpty)
        await coordinator.tick()
        #expect(coordinator.activeContextIDs == [home.id])
    }

    @Test("launch restores the persistent context without arrival actions")
    func launchRestoreRunsNoActions() async throws {
        var settings = testSettings()
        settings.persistentContextIDs = [home.id]
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], actions: [record("homeIn", home.id)], settings: settings))
        await harness.coordinator.start()

        #expect(harness.coordinator.activeContextIDs == [home.id])
        #expect(harness.scheduler.history.isEmpty)
        await harness.scheduler.runAll()
        #expect(harness.handler.performed.isEmpty)
    }

    @Test("restore is skipped when disabled and unknown persistent IDs are dropped")
    func launchRestoreDisabled() async throws {
        var settings = testSettings()
        settings.persistentContextIDs = [home.id]
        settings.restorePersistentContext = false
        let harness = try CoordinatorHarness(configuration: Configuration(contexts: [home], settings: settings))
        await harness.coordinator.start()
        #expect(harness.coordinator.activeContextIDs.isEmpty)

        settings.restorePersistentContext = true
        settings.persistentContextIDs = [UUID()]
        let other = try CoordinatorHarness(configuration: Configuration(contexts: [home], settings: settings))
        await other.coordinator.start()
        #expect(other.coordinator.activeContextIDs.isEmpty)
    }

    @Test("forcing runs a full transition; sticky blocks automatic switching until unstuck")
    func forceAndSticky() async throws {
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home, work],
            rules: [keyedRule("office", work.id)],
            actions: [record("homeIn", home.id)],
            settings: testSettings()
        ))
        let coordinator = harness.coordinator!
        await coordinator.start()
        coordinator.stickForcedContexts = true

        coordinator.forceContext(home.id)
        #expect(coordinator.activeContextIDs == [home.id])
        #expect(coordinator.forcedContextIDs == [home.id])
        await harness.scheduler.runAll()
        #expect(harness.handler.performed == ["homeIn"])

        harness.source.matchingKeys = ["office"]
        await coordinator.tick()
        #expect(coordinator.activeContextIDs == [home.id])

        coordinator.stickForcedContexts = false
        await coordinator.tick()
        #expect(coordinator.activeContextIDs == [work.id])
        #expect(coordinator.forcedContextIDs.isEmpty)
    }

    @Test("forcing an unknown context does nothing")
    func forceUnknown() async throws {
        let harness = try CoordinatorHarness(configuration: Configuration(contexts: [home], settings: testSettings()))
        harness.coordinator.forceContext(UUID())
        #expect(harness.coordinator.activeContextIDs.isEmpty)
        #expect(harness.coordinator.forcedContextIDs.isEmpty)
    }

    @Test("switching can be toggled off and the choice is persisted")
    func toggleSwitching() async throws {
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], rules: [keyedRule("k", home.id)], settings: testSettings()))
        let coordinator = harness.coordinator!
        await coordinator.start()
        coordinator.setSwitchingEnabled(false)
        harness.source.matchingKeys = ["k"]
        await coordinator.tick()

        #expect(coordinator.activeContextIDs.isEmpty)
        #expect(harness.store.load().configuration.settings.enableSwitching == false)

        coordinator.setSwitchingEnabled(true)
        await coordinator.tick()
        #expect(coordinator.activeContextIDs == [home.id])
    }

    @Test("wake, network, app and microphone triggers cause an immediate tick")
    func triggersTick() async throws {
        let harness = try CoordinatorHarness(configuration: Configuration(contexts: [home], settings: testSettings()))
        await harness.coordinator.start()
        #expect(harness.triggers.isRunning)
        let afterLaunch = harness.source.refreshCount
        #expect(afterLaunch == 1)

        await harness.triggers.fire(.wake)
        #expect(harness.source.refreshCount == afterLaunch + 1)
        await harness.triggers.fire(.networkChange)
        #expect(harness.source.refreshCount == afterLaunch + 2)
        await harness.triggers.fire(.applicationLaunched)
        #expect(harness.source.refreshCount == afterLaunch + 3)
        await harness.triggers.fire(.microphoneChange)
        #expect(harness.source.refreshCount == afterLaunch + 4)
    }

    @Test("a microphone trigger confirms a smoothed switch on a short follow-up tick")
    func microphoneTriggerConfirmsSmoothing() async throws {
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], rules: [keyedRule("k", home.id)], settings: testSettings(smoothing: true)))
        let coordinator = harness.coordinator!
        await coordinator.start()
        harness.source.matchingKeys = ["k"]

        await harness.triggers.fire(.microphoneChange)

        // The trigger is the first evaluation; smoothing needs one more. It must not wait for the
        // periodic timer (10 s by default).
        #expect(coordinator.activeContextIDs.isEmpty)
        #expect(harness.scheduler.history == [0.2])

        await harness.scheduler.runAll()
        #expect(coordinator.activeContextIDs == [home.id])
    }

    @Test("a trigger with no smoothing candidate schedules no follow-up tick")
    func triggerWithoutCandidateSchedulesNothing() async throws {
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], rules: [keyedRule("k", home.id)], settings: testSettings(smoothing: true)))
        await harness.coordinator.start()

        await harness.triggers.fire(.microphoneChange)

        #expect(harness.scheduler.history.isEmpty)
    }

    @Test("repeated triggers do not stack follow-up ticks")
    func repeatedTriggersScheduleOneFollowUp() async throws {
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home, work],
            rules: [keyedRule("k", home.id), keyedRule("w", work.id)],
            settings: testSettings(smoothing: true)))
        let coordinator = try #require(harness.coordinator)
        await coordinator.start()

        harness.source.matchingKeys = ["k"]
        await harness.triggers.fire(.microphoneChange)
        // The second trigger replaces the candidate, so it is unconfirmed again and asks for a follow-up
        // while the first one is still scheduled.
        harness.source.matchingKeys = ["w"]
        await harness.triggers.fire(.microphoneChange)

        #expect(coordinator.activeContextIDs.isEmpty)
        #expect(harness.scheduler.history == [0.2])
        await harness.scheduler.runAll()
        #expect(coordinator.activeContextIDs == [work.id])
    }

    @Test("a follow-up scheduled before stop does not evaluate after stop")
    func followUpAfterStopIsNoOp() async throws {
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], rules: [keyedRule("k", home.id)], settings: testSettings(smoothing: true)))
        let coordinator = try #require(harness.coordinator)
        await coordinator.start()
        harness.source.matchingKeys = ["k"]

        await harness.triggers.fire(.microphoneChange)
        #expect(harness.scheduler.history == [0.2])

        coordinator.stop()
        let refreshesAfterStop = harness.source.refreshCount
        let activeAfterStop = coordinator.activeContextIDs

        await harness.scheduler.runAll()

        #expect(harness.source.refreshCount == refreshesAfterStop)
        #expect(coordinator.activeContextIDs == activeAfterStop)
        #expect(coordinator.activeContextIDs.isEmpty)
    }

    @Test("the follow-up clears the pending flag so a later trigger schedules a new one")
    func followUpClearsPendingFlag() async throws {
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home, work],
            rules: [keyedRule("k", home.id), keyedRule("w", work.id)],
            settings: testSettings(smoothing: true)))
        let coordinator = try #require(harness.coordinator)
        await coordinator.start()

        harness.source.matchingKeys = ["k"]
        await harness.triggers.fire(.microphoneChange)
        await harness.scheduler.runAll()
        #expect(coordinator.activeContextIDs == [home.id])
        #expect(harness.scheduler.history == [0.2])

        // A new microphone trigger with a new candidate must schedule again: the flag was cleared.
        harness.source.matchingKeys = ["w"]
        await harness.triggers.fire(.microphoneChange)
        #expect(harness.scheduler.history == [0.2, 0.2])
        await harness.scheduler.runAll()
        #expect(coordinator.activeContextIDs == [work.id])
    }

    @Test("a trigger other than the microphone schedules no follow-up tick",
          arguments: TriggerEvent.allCases.filter { $0 != .microphoneChange })
    func otherTriggersScheduleNoFollowUp(event: TriggerEvent) async throws {
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], rules: [keyedRule("k", home.id)], settings: testSettings(smoothing: true)))
        let coordinator = try #require(harness.coordinator)
        await coordinator.start()
        harness.source.matchingKeys = ["k"]

        await harness.triggers.fire(event)

        #expect(coordinator.activeContextIDs.isEmpty)
        #expect(harness.scheduler.history.isEmpty)

        // The candidate is confirmed by the next timer tick, as before.
        await harness.timer.fire()
        #expect(coordinator.activeContextIDs == [home.id])
    }

    @Test("a microphone trigger that arrives during a tick still gets its follow-up tick")
    func microphoneTriggerDuringTickSchedulesFollowUp() async throws {
        let gated = GatedSource()
        var settings = testSettings(smoothing: true)
        settings.enabledSources.insert(gated.id)
        let harness = try CoordinatorHarness(
            configuration: Configuration(
                contexts: [home],
                rules: [Rule(type: GatedSource.ruleType, objects: [["key": "k"]], contextID: home.id, confidence: 0.9)],
                settings: settings),
            extraSources: [gated])
        let coordinator = try #require(harness.coordinator)
        await coordinator.start()

        // A timer tick reads the old evidence and is then held inside its refresh.
        gated.holdNextRefresh = true
        let timerTick = Task { await harness.timer.fire() }
        for _ in 0..<1000 where !gated.isHolding {
            await Task.yield()
        }
        try #require(gated.isHolding)

        // The trigger finds a tick in progress, so its evaluation runs as that tick's second pass.
        gated.matchingKeys = ["k"]
        await harness.triggers.fire(.microphoneChange)
        #expect(harness.scheduler.history.isEmpty)

        gated.release()
        await timerTick.value

        #expect(coordinator.activeContextIDs.isEmpty)
        #expect(harness.scheduler.history == [0.2])
        await harness.scheduler.runAll()
        #expect(coordinator.activeContextIDs == [home.id])
    }

    @Test("leaving a smoothed context from a microphone trigger also confirms quickly")
    func microphoneTriggerConfirmsDeparture() async throws {
        var settings = testSettings(smoothing: true)
        settings.allowMultipleActiveContexts = true
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home, work],
            rules: [keyedRule("k", home.id), keyedRule("w", work.id)],
            settings: settings))
        let coordinator = harness.coordinator!
        harness.source.matchingKeys = ["k", "w"]
        await coordinator.start()
        await coordinator.tick()
        await harness.scheduler.runAll()
        #expect(coordinator.activeContextIDs == [home.id, work.id])

        harness.source.matchingKeys = ["w"]
        await harness.triggers.fire(.microphoneChange)

        // The first trigger tick only records the deactivation candidate.
        #expect(coordinator.activeContextIDs == [home.id, work.id])
        #expect(harness.scheduler.history.last == ControlAppCoordinator.smoothingConfirmationDelay)

        await harness.scheduler.runAll()
        #expect(coordinator.activeContextIDs == [work.id])
    }

    @Test("a microphone trigger without smoothing switches immediately")
    func microphoneTriggerWithoutSmoothingIsImmediate() async throws {
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], rules: [keyedRule("k", home.id)], settings: testSettings()))
        let coordinator = harness.coordinator!
        await coordinator.start()
        harness.source.matchingKeys = ["k"]

        await harness.triggers.fire(.microphoneChange)

        #expect(coordinator.activeContextIDs == [home.id])
        #expect(harness.scheduler.history.isEmpty)
    }

    @Test("the periodic timer uses the update interval and ticks")
    func timerTicks() async throws {
        var settings = testSettings()
        settings.updateInterval = 30
        let harness = try CoordinatorHarness(configuration: Configuration(contexts: [home], settings: settings))
        await harness.coordinator.start()
        #expect(harness.timer.interval == 30)
        let before = harness.source.refreshCount
        await harness.timer.fire()
        #expect(harness.source.refreshCount == before + 1)

        settings.updateInterval = 5
        harness.coordinator.updateSettings(settings)
        #expect(harness.timer.interval == 5)

        harness.coordinator.stop()
        #expect(harness.timer.interval == nil)
        #expect(!harness.triggers.isRunning)
        #expect(!harness.source.running)
    }

    @Test("removing a context cascades rules and actions and clears references")
    func removeContextCascades() async throws {
        let office = ContextItem(parentID: home.id, name: "Office")
        var settings = testSettings()
        settings.defaultContextID = office.id
        settings.persistentContextIDs = [office.id]
        let contextRule = Rule(type: .contextActive, objects: [["context": office.id.uuidString]], contextID: work.id)
        let workRule = keyedRule("w", work.id)
        let workAction = record("workIn", work.id)
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home, office, work],
            rules: [keyedRule("h", home.id), keyedRule("o", office.id), contextRule, workRule],
            actions: [record("officeIn", office.id), record("homeOut", home.id, when: .departure), workAction],
            settings: settings
        ))
        let coordinator = harness.coordinator!
        await coordinator.start()
        coordinator.forceContext(office.id)
        #expect(coordinator.activeContextIDs == [office.id])

        let removed = coordinator.removeContext(home.id)

        #expect(Set(removed) == [home.id, office.id])
        #expect(coordinator.tree.contexts == [work])
        #expect(coordinator.rules == [workRule])
        #expect(coordinator.actions == [workAction])
        #expect(coordinator.settings.defaultContextID == nil)
        #expect(coordinator.settings.persistentContextIDs.isEmpty)
        #expect(coordinator.activeContextIDs.isEmpty)
        #expect(coordinator.forcedContextIDs.isEmpty)
        #expect(harness.contextSource.contexts == [work])

        let saved = harness.store.load().configuration
        #expect(saved.contexts == [work])
        #expect(saved.rules == [workRule])
        #expect(saved.actions == [workAction])
        #expect(saved.settings.defaultContextID == nil)
    }

    @Test("removing a context drops only the context-active objects that refer to it")
    func removeContextDropsReferencingObjects() async throws {
        let office = ContextItem(parentID: home.id, name: "Office")
        let gym = ContextItem(name: "Gym")
        let homeObject = ["context": home.id.uuidString]
        let officeObject = ["context": office.id.uuidString]
        let gymObject = ["context": gym.id.uuidString]
        let badObject = ["context": "nope"]
        // Mixed: loses the Office object but keeps Gym.
        let mixed = Rule(type: .contextActive, objects: [officeObject, gymObject], contextID: work.id)
        // Every object refers to the removed subtree → the rule goes.
        let onlyRemoved = Rule(type: .contextActive, objects: [homeObject, officeObject], contextID: work.id)
        // Unparseable objects stay with the surviving ones.
        let withBad = Rule(type: .contextActive, objects: [badObject, homeObject], contextID: gym.id)
        // Nothing to drop: an already-empty rule is not touched.
        let empty = Rule(type: .contextActive, objects: [], contextID: work.id)
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home, office, work, gym],
            rules: [mixed, onlyRemoved, withBad, empty, keyedRule("h", home.id)],
            settings: testSettings()
        ))
        let coordinator = harness.coordinator!
        await coordinator.start()

        coordinator.removeContext(home.id)

        var trimmedMixed = mixed
        trimmedMixed.objects = [gymObject]
        var trimmedBad = withBad
        trimmedBad.objects = [badObject]
        #expect(coordinator.rules == [trimmedMixed, trimmedBad, empty])
        #expect(harness.store.load().configuration.rules == [trimmedMixed, trimmedBad, empty])
        #expect(harness.source.lastRules == [trimmedMixed, trimmedBad, empty])
    }

    @Test("edits are persisted and rule edits reach the sources")
    func editsPersisted() async throws {
        let harness = try CoordinatorHarness(configuration: Configuration(settings: testSettings()))
        let coordinator = harness.coordinator!

        try coordinator.addContext(home)
        var renamed = home
        renamed.name = "House"
        try coordinator.updateContext(renamed)
        var rule = keyedRule("k", home.id)
        try coordinator.addRule(rule)
        rule.confidence = 0.5
        try coordinator.updateRule(rule)
        var action = record("in", home.id)
        try coordinator.addAction(action)
        action.delay = 4
        try coordinator.updateAction(action)
        var settings = coordinator.settings
        settings.minimumConfidence = 0.6
        coordinator.updateSettings(settings)

        #expect(harness.source.lastRules == [rule])
        #expect(coordinator.contextSource?.contexts == [renamed])
        let saved = harness.store.load().configuration
        #expect(saved.contexts == [renamed])
        #expect(saved.rules == [rule])
        #expect(saved.actions == [action])
        #expect(saved.settings.minimumConfidence == 0.6)

        coordinator.removeRule(rule.id)
        coordinator.removeAction(action.id)
        #expect(harness.source.lastRules.isEmpty)
        #expect(harness.store.load().configuration.rules.isEmpty)
        #expect(harness.store.load().configuration.actions.isEmpty)
    }

    @Test("edits referencing unknown items are rejected")
    func invalidEdits() throws {
        let harness = try CoordinatorHarness(configuration: Configuration(contexts: [home], settings: testSettings()))
        let coordinator = harness.coordinator!
        #expect(throws: CoordinatorError.unknownContext) { try coordinator.addRule(keyedRule("k", UUID())) }
        #expect(throws: CoordinatorError.unknownContext) { try coordinator.addAction(record("x", UUID())) }
        #expect(throws: CoordinatorError.unknownRule) { try coordinator.updateRule(keyedRule("k", home.id)) }
        #expect(throws: CoordinatorError.unknownAction) { try coordinator.updateAction(record("x", home.id)) }
        #expect(throws: ContextTreeError.notFound) { try coordinator.updateContext(work) }
    }

    @Test("first launch enables every registered source and persists settings")
    func firstLaunchEnablesSources() throws {
        let harness = try CoordinatorHarness()
        #expect(harness.coordinator.settings.enabledSources == ["keyed", .contextEvidence])
        #expect(harness.store.load().configuration.settings.enabledSources == ["keyed", .contextEvidence])
    }

    @Test("existing settings keep their enabled sources")
    func existingSettingsKeepSources() throws {
        var settings = Settings()
        settings.enabledSources = []
        let harness = try CoordinatorHarness(configuration: Configuration(settings: settings))
        #expect(harness.coordinator.settings.enabledSources.isEmpty)
    }

    @Test("load errors are written to the event log")
    func loadErrorsLogged() throws {
        let harness = try CoordinatorHarness(configuration: Configuration(settings: testSettings()))
        try Data("not json".utf8).write(to: harness.store.url(for: .rules))
        harness.makeCoordinator()
        #expect(harness.coordinator.eventLog.entries.contains { $0.level == .error && $0.message.contains("rules.json") })
    }

    @Test("failed actions are logged")
    func failedActionLogged() async throws {
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], actions: [record("bad", home.id, fail: true)], settings: testSettings()))
        harness.coordinator.forceContext(home.id)
        await harness.scheduler.runAll()
        #expect(harness.handler.performed == ["bad"])
        // Unnamed actions are logged by their type.
        #expect(harness.coordinator.eventLog.entries.contains {
            $0.level == .error && $0.message.contains("record") && $0.message.contains("failed")
        })
    }

    @Test("context switches post a notification when notifications are enabled")
    func notificationsOn() async throws {
        let notifier = RecordingNotifier()
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home, work], rules: [keyedRule("office", work.id)], actions: [], settings: testSettings()
        ), notifier: notifier)
        let coordinator = harness.coordinator!
        await coordinator.start()
        await harness.scheduler.runAll()
        #expect(notifier.authorizationRequests == 1)
        #expect(notifier.posted.isEmpty)

        harness.source.matchingKeys = ["office"]
        await coordinator.tick()
        await harness.scheduler.runAll()
        #expect(notifier.posted.map(\.body) == ["Switched to Work"])
        #expect(notifier.posted.first?.title == "ControlApp")

        coordinator.forceContext(home.id)
        await harness.scheduler.runAll()
        #expect(notifier.posted.map(\.body) == ["Switched to Work", "Switched to Home"])
        #expect(notifier.posted.map(\.category) == [nil, nil])
        coordinator.stop()
    }

    @Test("no notification or authorization request when notifications are disabled")
    func notificationsOff() async throws {
        var settings = testSettings()
        settings.notificationsEnabled = false
        let notifier = RecordingNotifier()
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home, work], rules: [keyedRule("office", work.id)], actions: [], settings: settings
        ), notifier: notifier)
        let coordinator = harness.coordinator!
        await coordinator.start()
        harness.source.matchingKeys = ["office"]
        await coordinator.tick()
        coordinator.forceContext(home.id)
        await harness.scheduler.runAll()
        #expect(coordinator.activeContextIDs == [home.id])
        #expect(notifier.authorizationRequests == 0)
        #expect(notifier.posted.isEmpty)
        coordinator.stop()
    }

    @Test("an available update posts a notification when notifications are enabled")
    func updateAvailableNotificationOn() async throws {
        let notifier = RecordingNotifier()
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home, work], rules: [], actions: [], settings: testSettings()
        ), notifier: notifier)
        harness.coordinator.notifyUpdateAvailable(version: "1.0.1")
        await harness.scheduler.runAll()
        #expect(notifier.posted.map(\.title) == ["ControlApp"])
        #expect(notifier.posted.map(\.body) == ["ControlApp 1.0.1 is available"])
        // The marker a click on the notification is recognised by.
        #expect(notifier.posted.map(\.category) == [UpdateNotification.category])
    }

    @Test("an available update posts nothing when notifications are disabled")
    func updateAvailableNotificationOff() async throws {
        var settings = testSettings()
        settings.notificationsEnabled = false
        let notifier = RecordingNotifier()
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home, work], rules: [], actions: [], settings: settings
        ), notifier: notifier)
        harness.coordinator.notifyUpdateAvailable(version: "1.0.1")
        await harness.scheduler.runAll()
        #expect(notifier.posted.isEmpty)
    }

    @Test("scanning nearby networks reaches the Wi-Fi source")
    func scanNearby() async throws {
        let probe = FakeWiFiProbe(current: [], nearby: [WiFiNetwork(ssid: "Cafe", bssid: nil)])
        let wifi = WiFiSource(probe: probe, authorizer: FakeLocationAuthorizer(.authorized))
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("CoordinatorTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let coordinator = ControlAppCoordinator(
            store: ConfigStore(directory: directory), registry: SourceRegistry(sources: [wifi]),
            performer: ActionPerformer(), scheduler: ManualScheduler(), timer: FakeTimer(), triggers: FakeTriggers())
        await coordinator.scanNearbyNetworks()
        #expect(probe.scans == 1)
    }
}

@Suite("Coordinator action scheduling")
@MainActor
struct CoordinatorSchedulingTests {
    let home = ContextItem(name: "Home")
    let work = ContextItem(name: "Work")

    @Test("pending actions of a superseded transition do not fire")
    func supersededTransitionIsCancelled() async throws {
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home, work],
            actions: [
                record("homeOut", home.id, when: .departure, delay: 1),
                record("workIn", work.id),
                record("workOut", work.id, when: .departure),
            ],
            settings: testSettings()
        ))
        let coordinator = harness.coordinator!
        coordinator.forceContext(home.id)
        await harness.scheduler.runAll()

        // Home → Work: homeOut at +1 s, workIn right after it.
        coordinator.forceContext(work.id)
        await harness.scheduler.advance(by: 0.3)
        #expect(harness.handler.performed.isEmpty)

        // Back to Home before anything fired: Home was never left, Work never entered.
        coordinator.forceContext(home.id)
        await harness.scheduler.runAll()

        #expect(!harness.handler.performed.contains("homeOut"))
        #expect(!harness.handler.performed.contains("workIn"))
        #expect(coordinator.activeContextIDs == [home.id])
    }

    @Test("removing a context drops its pending actions")
    func removedContextActionsAreCancelled() async throws {
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home, work],
            actions: [record("homeIn", home.id, delay: 1), record("workIn", work.id)],
            settings: testSettings()
        ))
        let coordinator = harness.coordinator!
        coordinator.forceContext(home.id)
        coordinator.removeContext(home.id)
        await harness.scheduler.runAll()
        #expect(harness.handler.performed.isEmpty)
    }

    @Test("a later transition keeps pending actions of contexts that stay active")
    func unrelatedPendingActionsSurvive() async throws {
        var settings = testSettings()
        settings.allowMultipleActiveContexts = true
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home, work],
            rules: [keyedRule("h", home.id), keyedRule("w", work.id)],
            actions: [record("homeIn", home.id, delay: 5), record("workIn", work.id)],
            settings: settings
        ))
        let coordinator = harness.coordinator!
        harness.source.matchingKeys = ["h"]
        await coordinator.tick()
        await harness.scheduler.advance(by: 1)
        harness.source.matchingKeys = ["h", "w"]
        await coordinator.tick()
        #expect(coordinator.activeContextIDs == [home.id, work.id])

        await harness.scheduler.runAll()
        #expect(harness.handler.performed == ["workIn", "homeIn"])
    }

    @Test("a slow departure finishes before later departures and arrivals start")
    func slowDepartureDelaysLaterActions() async throws {
        var settings = testSettings()
        settings.persistentContextIDs = [home.id]
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home, work],
            actions: [
                record("slowOut", home.id, when: .departure, delay: 0.2, slow: true),
                record("fastOut", home.id, when: .departure, delay: 0.8),
                record("workIn", work.id),
            ],
            settings: settings
        ))
        let coordinator = harness.coordinator!
        await coordinator.start()
        coordinator.forceContext(work.id)

        await harness.scheduler.runAllConcurrently()

        #expect(harness.handler.performed == ["slowOut:start", "slowOut", "fastOut", "workIn"])
    }
}

@Suite("Coordinator pending action edits")
@MainActor
struct CoordinatorPendingEditTests {
    let home = ContextItem(name: "Home")
    let work = ContextItem(name: "Work")

    /// Home is forced with its arrival action still one second away.
    private func harnessWithPendingArrival() throws -> (CoordinatorHarness, ActionItem) {
        let action = record("homeIn", home.id, delay: 1)
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home, work], actions: [action], settings: testSettings()))
        harness.coordinator.forceContext(home.id)
        return (harness, action)
    }

    @Test("an action removed while pending does not run")
    func removedWhilePending() async throws {
        let (harness, action) = try harnessWithPendingArrival()
        harness.coordinator.removeAction(action.id)
        await harness.scheduler.runAll()
        #expect(harness.handler.performed.isEmpty)
        #expect(harness.coordinator.eventLog.entries.contains { $0.message.contains("skipped") })
    }

    @Test("an action disabled while pending does not run")
    func disabledWhilePending() async throws {
        let (harness, action) = try harnessWithPendingArrival()
        var edited = action
        edited.enabled = false
        try harness.coordinator.updateAction(edited)
        await harness.scheduler.runAll()
        #expect(harness.handler.performed.isEmpty)
    }

    @Test("an action edited while pending runs as edited")
    func editedWhilePending() async throws {
        let (harness, action) = try harnessWithPendingArrival()
        var edited = action
        edited.objects[0]["name"] = "homeInEdited"
        try harness.coordinator.updateAction(edited)
        await harness.scheduler.runAll()
        #expect(harness.handler.performed == ["homeInEdited"])
    }

    @Test("an action moved to another context or phase while pending does not run")
    func movedWhilePending() async throws {
        let (harness, action) = try harnessWithPendingArrival()
        var moved = action
        moved.contextID = work.id
        try harness.coordinator.updateAction(moved)
        await harness.scheduler.runAll()
        #expect(harness.handler.performed.isEmpty)

        let (other, otherAction) = try harnessWithPendingArrival()
        var departureOnly = otherAction
        departureOnly.when = .departure
        try other.coordinator.updateAction(departureOnly)
        await other.scheduler.runAll()
        #expect(other.handler.performed.isEmpty)
    }
}

@Suite("Coordinator bounce netting")
@MainActor
struct CoordinatorBounceTests {
    let home = ContextItem(name: "Home")
    let work = ContextItem(name: "Work")

    private func actions(homeOutDelays: [TimeInterval]) -> [ActionItem] {
        homeOutDelays.map { record("homeOut\(Int($0))", home.id, when: .departure, delay: $0) } + [
            record("homeIn", home.id),
            record("workIn", work.id),
            record("workOut", work.id, when: .departure),
        ]
    }

    @Test("leaving and returning before any action started runs nothing")
    func bounceRunsNothing() async throws {
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home, work], actions: actions(homeOutDelays: [1]), settings: testSettings()))
        let coordinator = harness.coordinator!
        coordinator.forceContext(home.id)
        await harness.scheduler.runAll()
        #expect(harness.handler.performed == ["homeIn"])

        // Home → Work: homeOut1 at +1 s, workIn right after it.
        coordinator.forceContext(work.id)
        await harness.scheduler.advance(by: 0.3)
        // Back before anything fired: Home was never left and Work never entered, so neither is
        // arrived at or departed from now.
        coordinator.forceContext(home.id)
        await harness.scheduler.runAll()

        #expect(harness.handler.performed == ["homeIn"])
        #expect(coordinator.activeContextIDs == [home.id])

        // The netting applies to that one bounce only.
        coordinator.forceContext(work.id)
        await harness.scheduler.runAll()
        #expect(harness.handler.performed == ["homeIn", "homeOut1", "workIn"])
        coordinator.forceContext(home.id)
        await harness.scheduler.runAll()
        #expect(harness.handler.performed == ["homeIn", "homeOut1", "workIn", "workOut", "homeIn"])
    }

    @Test("returning after the departure started still runs the arrival")
    func partlyStartedDepartureKeepsCounterpart() async throws {
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home, work], actions: actions(homeOutDelays: [0, 5]), settings: testSettings()))
        let coordinator = harness.coordinator!
        coordinator.forceContext(home.id)
        await harness.scheduler.runAll()

        // Home → Work: homeOut5, then homeOut0 at once, workIn at +5 s.
        coordinator.forceContext(work.id)
        await harness.scheduler.advance(by: 1)
        #expect(harness.handler.performed == ["homeIn", "homeOut0"])

        // Home was partly left, so it is arrived at again; Work was never entered, so it is not departed.
        coordinator.forceContext(home.id)
        await harness.scheduler.runAll()
        #expect(harness.handler.performed == ["homeIn", "homeOut0", "homeIn"])
    }

    @Test("moving a context away and back before any action started runs nothing")
    func reparentBounceRunsNothing() async throws {
        let office = ContextItem(parentID: home.id, name: "Office")
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home, office, work], actions: actions(homeOutDelays: [1]), settings: testSettings()))
        let coordinator = harness.coordinator!
        coordinator.forceContext(office.id)
        await harness.scheduler.runAll()
        #expect(harness.handler.performed == ["homeIn"])

        try coordinator.reparentContext(office.id, to: work.id)
        await harness.scheduler.advance(by: 0.3)
        try coordinator.reparentContext(office.id, to: home.id)
        await harness.scheduler.runAll()

        #expect(harness.handler.performed == ["homeIn"])
    }
}

@Suite("Coordinator action watchdog")
@MainActor
struct CoordinatorWatchdogTests {
    let home = ContextItem(name: "Home")

    @Test("an action that never returns is given up on and later actions still run")
    func hungActionDoesNotStallQueue() async throws {
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home],
            actions: [record("stuck", home.id, hang: true), record("next", home.id, delay: 1)],
            settings: testSettings()
        ), actionTimeout: 0.05)
        let coordinator = harness.coordinator!
        coordinator.forceContext(home.id)

        let run = Task { @MainActor in await harness.scheduler.runAllConcurrently() }
        for _ in 0..<200 where !harness.handler.performed.contains("next") {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(harness.handler.performed == ["stuck:start", "next"])
        #expect(coordinator.eventLog.entries.contains {
            // Unnamed actions are logged by their type.
            $0.level == .error && $0.message.contains("record") && $0.message.contains("did not finish within 0.05 s")
        })

        harness.handler.releaseHung()
        await run.value
    }

    @Test("a handler's own time limit extends the watchdog")
    func ownLimitExtendsWatchdog() async throws {
        // Takes 50 ms: longer than the watchdog, well within the limit the handler reports.
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home],
            actions: [record("long", home.id, slow: true, limit: 5), record("next", home.id, delay: 1)],
            settings: testSettings()
        ), actionTimeout: 0.001)
        harness.coordinator.forceContext(home.id)
        await harness.scheduler.runAllConcurrently()
        #expect(harness.handler.performed == ["long:start", "long", "next"])
    }

    @Test("a multi-app action is not cut by the watchdog and its failures are logged once, by name")
    func multiAppActionLogsAggregatedFailure() async throws {
        let zoom = "us.zoom.xos", slack = "com.tinyspeck.slackmacgap", mail = "com.apple.mail"
        // Zoom never answers and Slack fails: together they outlast the watchdog, but not the handler's limit.
        let actuator = FakeSystemActuator(
            appFailures: [slack: ActionError.failed("No application with bundle ID \(slack)")],
            hangingBundleIDs: [zoom])
        let open = ActionItem(type: .openApplication, objects: [
            ["bundleID": zoom, "name": "Zoom"], ["bundleID": slack, "name": "Slack"], ["bundleID": mail, "name": "Mail"],
        ], contextID: home.id)
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], actions: [open, record("next", home.id, delay: 1)], settings: testSettings()
        ), actionTimeout: 0.001, extraHandlers: [OpenApplicationAction(actuator: actuator, perAppTimeout: 0.05)])
        harness.coordinator.forceContext(home.id)
        await harness.scheduler.runAllConcurrently()
        actuator.releaseHung()

        #expect(actuator.calls == [.openApplication(zoom), .openApplication(slack), .openApplication(mail)])
        #expect(harness.handler.performed == ["next"])
        let messages = harness.coordinator.eventLog.entries.map(\.message)
        #expect(harness.coordinator.eventLog.entries.contains {
            $0.message == "Arrival action \"Open Zoom, Slack +1\" failed: Could not open Zoom, Slack"
                && $0.level == .error
        })
        #expect(!messages.contains { $0.contains("did not finish within") })
        BundleIDVisibility.assertNone(in: messages)
    }
}

@Suite("Coordinator action diagnostics")
@MainActor
struct CoordinatorActionDiagnosticsTests {
    let home = ContextItem(name: "Home")

    @Test("player lines are logged as detailed entries before the failure line")
    func linesBeforeFailure() async throws {
        let actuator = FakeSystemActuator(runningBundleIDs: ["com.apple.Music", "com.spotify.client"],
                                          failingScriptMarker: "com.spotify.client",
                                          scriptError: .failed("Not authorized"))
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], actions: [ActionItem(type: .pauseMusic, contextID: home.id)], settings: testSettings()
        ), extraHandlers: [PauseMusicAction(actuator: actuator)])
        harness.coordinator.forceContext(home.id)
        await harness.scheduler.runAll()

        let entries = harness.coordinator.eventLog.entries
        let prefix = "Arrival action \"Pause music\" (Home): "
        let music = try #require(entries.firstIndex {
            $0.detailed && $0.message == prefix + "Apple Music is running, pause script sent"
        })
        let spotify = try #require(entries.firstIndex {
            $0.detailed && $0.message == prefix + "Spotify is running, pause script failed: Not authorized"
        })
        let failure = try #require(entries.firstIndex {
            !$0.detailed && $0.message == "Arrival action \"Pause music\" failed: Could not pause Spotify: Not authorized"
        })
        #expect(music < spotify && spotify < failure)
    }

    @Test("a line reported before the watchdog gives up is kept; one reported after it is marked as late")
    func linesAroundTimeout() async throws {
        let handler = HangingDiagnosticsHandler()
        // Released on every path, so a failed requirement cannot leave the handler polling forever.
        defer { handler.releaseHung() }
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], actions: [ActionItem(type: HangingDiagnosticsHandler.type, contextID: home.id)],
            settings: testSettings()
        ), actionTimeout: 0.05, extraHandlers: [handler])
        let coordinator = harness.coordinator!
        coordinator.forceContext(home.id)
        await harness.scheduler.runAll()

        let prefix = "Arrival action \"diagnose\" (Home): "
        var messages = coordinator.eventLog.entries.map(\.message)
        let before = try #require(messages.firstIndex(of: prefix + "before"))
        let timeout = try #require(messages.firstIndex { $0.contains("did not finish within 0.05 s") })
        #expect(before < timeout)

        handler.releaseHung()
        let late = prefix + "after (reported after the action was given up on)"
        for _ in 0..<200 where !coordinator.eventLog.entries.contains(where: { $0.message == late }) {
            try await Task.sleep(for: .milliseconds(10))
        }
        messages = coordinator.eventLog.entries.map(\.message)
        let lateIndex = try #require(messages.firstIndex(of: late))
        #expect(lateIndex > timeout)
        #expect(coordinator.eventLog.entries[lateIndex].detailed)
    }

    @Test("a handler without diagnostics adds only the start and duration lines")
    func noDiagnostics() async throws {
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], actions: [record("plain", home.id)], settings: testSettings()
        ))
        harness.coordinator.forceContext(home.id)
        await harness.scheduler.runAll()

        let lines = harness.coordinator.eventLog.entries
            .filter { $0.detailed && $0.message.hasPrefix("Arrival action \"record\" (Home)") }
            .map(\.message)
        try #require(lines.count == 2)
        #expect(lines[0].hasPrefix("Arrival action \"record\" (Home) started (job "))
        #expect(lines[1].hasPrefix("Arrival action \"record\" (Home) took "))
    }
}

@Suite("Task repeating timer")
@MainActor
struct TaskRepeatingTimerTests {
    @Test("an absurd interval does not trap")
    func hugeInterval() async throws {
        let timer = TaskRepeatingTimer()
        timer.start(interval: 1e19) {}
        try await Task.sleep(for: .milliseconds(50))
        timer.stop()
    }
}

@Suite("Coordinator reparenting")
@MainActor
struct CoordinatorReparentTests {
    let home = ContextItem(name: "Home")
    let work = ContextItem(name: "Work")
    let away = ContextItem(name: "Away")

    private func makeHarness(office: ContextItem) throws -> CoordinatorHarness {
        try CoordinatorHarness(configuration: Configuration(
            contexts: [home, office, work, away],
            actions: [
                record("homeIn", home.id),
                record("homeOut", home.id, when: .departure),
                record("officeIn", office.id),
                record("officeOut", office.id, when: .departure),
                record("workIn", work.id),
                record("workOut", work.id, when: .departure),
            ],
            settings: testSettings()
        ))
    }

    @Test("moving an active context leaves its old ancestors and enters the new ones")
    func reparentActiveContextRunsTransition() async throws {
        let office = ContextItem(parentID: home.id, name: "Office")
        let harness = try makeHarness(office: office)
        let coordinator = harness.coordinator!
        coordinator.forceContext(office.id)
        await harness.scheduler.runAll()
        #expect(harness.handler.performed == ["homeIn", "officeIn"])

        try coordinator.reparentContext(office.id, to: work.id)
        await harness.scheduler.runAll()

        // Office itself stays active: only the ancestors change.
        #expect(coordinator.activeContextIDs == [office.id])
        #expect(harness.handler.performed == ["homeIn", "officeIn", "homeOut", "workIn"])

        // Leaving later departs Office and Work, which was properly arrived at.
        coordinator.forceContext(away.id)
        await harness.scheduler.runAll()
        #expect(harness.handler.performed == ["homeIn", "officeIn", "homeOut", "workIn", "officeOut", "workOut"])
    }

    @Test("changing the parent through an update runs the same transition")
    func updateParentRunsTransition() async throws {
        var office = ContextItem(parentID: home.id, name: "Office")
        let harness = try makeHarness(office: office)
        let coordinator = harness.coordinator!
        coordinator.forceContext(office.id)
        await harness.scheduler.runAll()

        office.parentID = nil
        try coordinator.updateContext(office)
        await harness.scheduler.runAll()

        #expect(harness.handler.performed == ["homeIn", "officeIn", "homeOut"])
    }

    @Test("moving an inactive context runs nothing")
    func reparentInactiveContextRunsNothing() async throws {
        let office = ContextItem(parentID: home.id, name: "Office")
        let harness = try makeHarness(office: office)
        let coordinator = harness.coordinator!
        coordinator.forceContext(away.id)
        await harness.scheduler.runAll()

        try coordinator.reparentContext(office.id, to: work.id)
        await harness.scheduler.runAll()

        #expect(harness.handler.performed.isEmpty)
    }
}

@Suite("Event log")
struct EventLogTests {
    @Test("ring buffer keeps the newest 500 entries")
    func capacity() {
        var log = EventLog()
        for index in 0..<510 {
            log.append("entry \(index)")
        }
        #expect(log.entries.count == 500)
        #expect(log.entries.first?.message == "entry 10")
        #expect(log.entries.last?.message == "entry 509")
        #expect(Set(log.entries.map(\.id)).count == 500)
    }

    @Test("clear empties the log; levels are kept")
    func clearAndLevels() {
        var log = EventLog(capacity: 3)
        log.append("oops", level: .error, date: Date(timeIntervalSince1970: 5))
        #expect(log.entries.first?.level == .error)
        #expect(log.entries.first?.date == Date(timeIntervalSince1970: 5))
        log.clear()
        #expect(log.entries.isEmpty)
    }

    @Test("entries are normal unless explicitly marked detailed")
    func detailedFlagDefaultsToFalse() {
        var log = EventLog()
        log.append("normal")
        #expect(log.entries.first?.detailed == false)
    }

    @Test("a detailed entry keeps its id, date, level and message")
    func detailedEntryKeepsMetadata() {
        var log = EventLog()
        let date = Date(timeIntervalSince1970: 42)
        log.append("trace", level: .warning, detailed: true, date: date)
        let entry = log.entries.first
        #expect(entry?.id == 0)
        #expect(entry?.date == date)
        #expect(entry?.level == .warning)
        #expect(entry?.message == "trace")
        #expect(entry?.detailed == true)
    }

    @Test("detailed entries are bounded separately from normal entries")
    func detailedEntriesHaveSeparateCapacity() {
        var log = EventLog(capacity: 2, detailedCapacity: 3)
        for index in 0..<5 {
            log.append("normal \(index)")
        }
        for index in 0..<6 {
            log.append("detail \(index)", detailed: true)
        }
        #expect(log.entries.filter { $0.detailed == false }.map(\.message) == ["normal 3", "normal 4"])
        #expect(log.entries.filter(\.detailed).map(\.message) == ["detail 3", "detail 4", "detail 5"])

        var detailFlood = EventLog(capacity: 2, detailedCapacity: 3)
        detailFlood.append("keep 1")
        detailFlood.append("keep 2")
        for index in 0..<10 {
            detailFlood.append("detail \(index)", detailed: true)
        }
        #expect(detailFlood.entries.filter { $0.detailed == false }.map(\.message) == ["keep 1", "keep 2"])
        #expect(detailFlood.entries.filter(\.detailed).count == 3)

        // A normal flood must not evict detailed entries either.
        var normalFlood = EventLog(capacity: 2, detailedCapacity: 3)
        for index in 0..<5 {
            normalFlood.append("detail \(index)", detailed: true)
        }
        for index in 0..<10 {
            normalFlood.append("normal \(index)")
        }
        #expect(normalFlood.entries.filter(\.detailed).map(\.message) == ["detail 2", "detail 3", "detail 4"])
        #expect(normalFlood.entries.filter { $0.detailed == false }.map(\.message) == ["normal 8", "normal 9"])
    }

    @Test("eviction keeps the remaining entries in append order with their ids")
    func mixedEvictionKeepsOrder() {
        var log = EventLog(capacity: 2, detailedCapacity: 2)
        log.append("n0")
        log.append("d0", detailed: true)
        log.append("n1")
        log.append("d1", detailed: true)
        log.append("n2")
        log.append("d2", detailed: true)

        #expect(log.entries.map(\.message) == ["n1", "d1", "n2", "d2"])
        #expect(log.entries.map(\.id) == [2, 3, 4, 5])
    }

    @Test("clear resets the bounds: a full log refills to its capacity after a clear")
    func clearResetsBounds() {
        var log = EventLog(capacity: 2, detailedCapacity: 1)
        log.append("old 1")
        log.append("old 2")
        log.append("old trace", detailed: true)
        log.clear()

        log.append("new 1")
        log.append("new 2")
        log.append("new trace", detailed: true)

        #expect(log.entries.map(\.message) == ["new 1", "new 2", "new trace"])
    }

    @Test("a capacity below 1 is clamped to 1", arguments: [0, -3])
    func capacityIsClamped(capacity: Int) {
        var log = EventLog(capacity: capacity, detailedCapacity: capacity)
        #expect(log.capacity == 1)
        #expect(log.detailedCapacity == 1)

        log.append("n0")
        log.append("d0", detailed: true)
        log.append("n1")
        log.append("d1", detailed: true)

        #expect(log.entries.map(\.message) == ["n1", "d1"])
    }
}

@Suite("Coordinator detailed logging")
@MainActor
struct CoordinatorDetailedLogTests {
    let home = ContextItem(name: "Home")

    @Test("logDetail appends a detailed entry and log appends a normal entry")
    func logDetailAppendsDetailedEntry() throws {
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], settings: testSettings()))
        let coordinator = try #require(harness.coordinator)

        coordinator.log("normal")
        coordinator.logDetail("trace")

        #expect(coordinator.eventLog.entries.map(\.message) == ["normal", "trace"])
        #expect(coordinator.eventLog.entries.map(\.detailed) == [false, true])
    }

    @Test("each trigger folded into an in-flight tick is reported once per evaluation")
    func foldedTriggerIsLogged() async throws {
        let (harness, gated) = try await startedWithGatedRule()

        try await runHeldTimerTick(harness, gated) {
            await harness.triggers.fire(.networkChange)
            await harness.triggers.fire(.applicationActivated)
            await harness.triggers.fire(.networkChange)
            await harness.timer.fire()
            await harness.triggers.fire(.applicationActivated)
            await harness.triggers.fire(.networkChange)
        }

        let triggerLines = harness.coordinator.detailMessages.filter { $0.hasPrefix("Trigger ") }
        #expect(triggerLines == [
            "Trigger \"network change\" arrived during an evaluation; folded into it",
            "Trigger \"application activated\" arrived during an evaluation; folded into it",
        ])
    }

    /// What arrives during a held evaluation (nil: a timer tick) and the trigger its re-run names, if any.
    nonisolated static let foldedSequences: [([TriggerEvent?], String?)] = [
        ([.networkChange], "network change"),
        ([.networkChange, .wake], "wake"),
        ([nil], nil),
        ([.networkChange, nil], nil),
    ]

    @Test("the re-run caused by folded requests names the latest folded trigger, or none after a timer tick",
          arguments: foldedSequences)
    func rerunNamesLatestFoldedTrigger(folded: [TriggerEvent?], expectedTrigger: String?) async throws {
        let (harness, gated) = try await startedWithGatedRule()

        try await runHeldTimerTick(harness, gated) {
            for event in folded {
                if let event {
                    await harness.triggers.fire(event)
                } else {
                    await harness.timer.fire()
                }
            }
        }

        // Only the re-run sees the match, so its decision is the only new one.
        let decision = try #require(harness.coordinator.detailMessages.last { $0.hasPrefix("Switching decision: ") })
        let expectedEnd = expectedTrigger.map { "confidences: Home 90%; trigger: \($0)" } ?? "confidences: Home 90%"
        #expect(decision == "Switching decision: applied; active set changed: no context → Home; target: Home; "
            + "threshold 75%; " + expectedEnd)
    }

    /// A started coordinator with a gated rule on Home; the rule matches once the gated source is refreshed
    /// after its `matchingKeys` change.
    private func startedWithGatedRule() async throws -> (CoordinatorHarness, GatedSource) {
        let gated = GatedSource()
        var settings = testSettings()
        settings.enabledSources.insert(gated.id)
        let rule = Rule(type: GatedSource.ruleType, objects: [["key": "g"]], contextID: home.id, confidence: 0.9,
                        description: "Gate")
        let harness = try CoordinatorHarness(
            configuration: Configuration(contexts: [home], rules: [rule], settings: settings), extraSources: [gated])
        await harness.coordinator.start()
        return (harness, gated)
    }

    /// Fires a timer tick whose refresh is held, makes the gated rule match from the next refresh on, runs
    /// `whileHeld` and then lets the tick (and the re-run anything folded into it causes) finish.
    private func runHeldTimerTick(
        _ harness: CoordinatorHarness, _ gated: GatedSource, whileHeld: () async -> Void
    ) async throws {
        gated.holdNextRefresh = true
        let timerTick = Task { await harness.timer.fire() }
        for _ in 0..<1000 where !gated.isHolding {
            await Task.yield()
        }
        try #require(gated.isHolding)
        gated.matchingKeys = ["g"]
        await whileHeld()
        gated.release()
        await timerTick.value
    }

    @Test("ordinary triggers and periodic timer ticks add no detailed entries",
          arguments: [TriggerEvent.applicationActivated, .wake, .microphoneChange])
    func ordinaryTriggerIsSilent(event: TriggerEvent) async throws {
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], settings: testSettings()))
        let coordinator = try #require(harness.coordinator)
        await coordinator.start()
        let before = coordinator.eventLog.entries.filter(\.detailed).count

        await harness.triggers.fire(event)
        await harness.timer.fire()

        #expect(coordinator.eventLog.entries.filter(\.detailed).count == before)
    }

    @Test("scheduling the smoothing follow-up tick produces a detailed entry")
    func smoothingFollowUpIsLogged() async throws {
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], rules: [keyedRule("k", home.id)], settings: testSettings(smoothing: true)))
        let coordinator = try #require(harness.coordinator)
        await coordinator.start()
        harness.source.matchingKeys = ["k"]

        await harness.triggers.fire(.microphoneChange)

        let followUps = coordinator.detailMessages.filter { $0.hasPrefix("Smoothing ") }
        #expect(followUps == ["Smoothing follow-up evaluation scheduled in 0.2 s"])
    }

    @Test("a source status change produces one detailed entry; the same status again does not")
    func sourceStatusChangeIsLoggedOnce() async throws {
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], settings: testSettings()))
        let coordinator = try #require(harness.coordinator)
        await coordinator.start()
        #expect(coordinator.detailMessages.contains("Source \"Keyed\" status: OK"))
        let baselineCount = coordinator.detailMessages.count

        harness.source.status = .noData
        await coordinator.tick()
        await coordinator.tick()
        harness.source.status = .unauthorized("Location access is denied")
        await coordinator.tick()
        await coordinator.tick()
        harness.source.status = .ok
        await coordinator.tick()

        let changes = coordinator.detailMessages.dropFirst(baselineCount).filter { $0.hasPrefix("Source ") }
        #expect(changes == [
            "Source \"Keyed\" status: no data (was OK)",
            "Source \"Keyed\" status: not authorized: Location access is denied (was no data)",
            "Source \"Keyed\" status: OK (was not authorized: Location access is denied)",
        ])
    }

    @Test("a disabled source writes no status line; enabled again it gets a fresh line")
    func disabledSourceStatusIsForgotten() async throws {
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], settings: testSettings()))
        let coordinator = try #require(harness.coordinator)
        await coordinator.start()
        var settings = coordinator.settings
        settings.enabledSources.remove("keyed")
        coordinator.updateSettings(settings)
        await coordinator.tick()
        let before = coordinator.detailMessages.count
        await coordinator.tick()
        #expect(coordinator.detailMessages.count == before, "a disabled source adds no lines")

        settings.enabledSources.insert("keyed")
        coordinator.updateSettings(settings)
        await coordinator.tick()

        let sourceLines = coordinator.detailMessages.dropFirst(before).filter { $0.hasPrefix("Source ") }
        #expect(sourceLines == ["Source \"Keyed\" status: OK"])
    }

    @Test("a source that is turned off from the start writes no status line")
    func sourceDisabledFromStartIsSilent() async throws {
        var settings = testSettings()
        settings.enabledSources = [.contextEvidence]
        let harness = try CoordinatorHarness(configuration: Configuration(contexts: [home], settings: settings))
        let coordinator = try #require(harness.coordinator)
        await coordinator.start()

        #expect(coordinator.detailMessages.contains { $0.hasPrefix("Source \"Keyed\"") } == false)
        #expect(coordinator.detailMessages.contains("Source \"Active Context\" status: OK"))
    }

    // MARK: Rule results and switching decisions

    @Test("a rule result change produces a detailed entry with the rule label and result")
    func ruleResultChangeIsLogged() async throws {
        let rule = describedRule("Desk", home.id)
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], rules: [rule], settings: testSettings()))
        let coordinator = try #require(harness.coordinator)
        await coordinator.start()
        #expect(coordinator.detailMessages.contains("Rule \"Desk\" (keyed, Home, 90%): does not match"))
        let before = coordinator.detailMessages.count

        harness.source.matchingKeys = ["k"]
        await coordinator.tick()

        let added = Array(coordinator.detailMessages.dropFirst(before))
        #expect(added.first == "Rule \"Desk\" (keyed, Home, 90%): matches")
        #expect(added.contains { $0.hasPrefix("Switching decision: applied; active set changed: no context → Home") })
    }

    @Test("a rule without a description is named by its summary")
    func ruleWithoutDescriptionUsesSummary() async throws {
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], rules: [keyedRule("k", home.id)], settings: testSettings()))
        let coordinator = try #require(harness.coordinator)
        await coordinator.start()

        #expect(coordinator.detailMessages.contains("Rule \"keyed key=k\" (keyed, Home, 90%): does not match"))
    }

    @Test("a negated rule's line shows the effective result and marks the rule as negated",
          arguments: [(true, "does not match"), (false, "matches")])
    func negatedRuleShowsEffectiveResult(sourceMatches: Bool, expected: String) async throws {
        let rule = describedRule("Desk", home.id, negate: true)
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], rules: [rule], settings: testSettings()))
        harness.source.matchingKeys = sourceMatches ? ["k"] : []
        let coordinator = try #require(harness.coordinator)
        await coordinator.start()

        #expect(coordinator.detailMessages.contains("Rule \"Desk\" (keyed, negated, Home, 90%): \(expected)"))
    }

    @Test("an unknown result names the reason, and a change of reason is logged")
    func unknownResultNamesReason() async throws {
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], rules: [describedRule("Desk", home.id)], settings: testSettings()))
        harness.source.status = .noData
        let coordinator = try #require(harness.coordinator)
        await coordinator.start()
        #expect(coordinator.detailMessages.contains(
            "Rule \"Desk\" (keyed, Home, 90%): unknown, source \"Keyed\" has no data"))

        harness.source.status = .unauthorized("Location access is denied")
        await coordinator.tick()

        #expect(coordinator.detailMessages.contains(
            "Rule \"Desk\" (keyed, Home, 90%): unknown, source \"Keyed\" is not authorized: Location access is denied"))
    }

    @Test("a rule whose source is turned off names the source")
    func disabledSourceIsNamed() async throws {
        var settings = testSettings()
        settings.enabledSources = [.contextEvidence]
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], rules: [describedRule("Desk", home.id)], settings: settings))
        let coordinator = try #require(harness.coordinator)
        await coordinator.start()

        #expect(coordinator.detailMessages.contains(
            "Rule \"Desk\" (keyed, Home, 90%): unknown, source \"Keyed\" is turned off"))
    }

    /// Rules without a definite result for reasons other than the source's state, with the reason text.
    nonisolated static let unknownReasonRules: [(RuleType, [[String: String]], String)] = [
        ("nosuch", [["key": "k"]], "Rule \"Desk\" (nosuch, Home, 90%): unknown, no evidence source handles this rule type"),
        (KeyedSource.ruleType, [], "Rule \"Desk\" (keyed, Home, 90%): unknown, the rule has no objects"),
        (KeyedSource.ruleType, [["other": "x"]],
         "Rule \"Desk\" (keyed, Home, 90%): unknown, its objects give no definite answer"),
    ]

    @Test("an unknown result that does not come from the source's state names its reason",
          arguments: unknownReasonRules)
    func unknownReasonText(type: RuleType, objects: [[String: String]], expected: String) async throws {
        let rule = Rule(type: type, objects: objects, contextID: home.id, confidence: 0.9, description: "Desk")
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], rules: [rule], settings: testSettings()))
        let coordinator = try #require(harness.coordinator)
        await coordinator.start()

        #expect(coordinator.detailMessages.filter { $0.hasPrefix("Rule ") } == [expected])
    }

    @Test("a rule on a context that does not exist (hand-edited file) names it as unknown")
    func ruleOnUnknownContext() async throws {
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], rules: [describedRule("Desk", UUID())], settings: testSettings()))
        let coordinator = try #require(harness.coordinator)
        await coordinator.start()

        #expect(coordinator.detailMessages.contains("Rule \"Desk\" (keyed, unknown context, 90%): does not match"))
    }

    @Test("editing a rule without changing its result writes a line with the new details")
    func editedRuleIsLoggedAgain() async throws {
        var rule = describedRule("Desk", home.id)
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], rules: [rule], settings: testSettings()))
        let coordinator = try #require(harness.coordinator)
        await coordinator.start()
        let before = coordinator.detailMessages.count

        rule.confidence = 0.8
        try coordinator.updateRule(rule)
        await coordinator.tick()

        let ruleLines = coordinator.detailMessages.dropFirst(before).filter { $0.hasPrefix("Rule ") }
        #expect(ruleLines == ["Rule \"Desk\" (keyed, Home, 80%): does not match"])
    }

    @Test("repeated unchanged ticks add no detailed entries")
    func unchangedTicksAreSilent() async throws {
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], rules: [describedRule("Desk", home.id)], settings: testSettings()))
        harness.source.matchingKeys = ["k"]
        let coordinator = try #require(harness.coordinator)
        await coordinator.start()
        await coordinator.tick()
        let before = coordinator.detailMessages

        await coordinator.tick()
        await harness.timer.fire()
        await harness.triggers.fire(.applicationActivated)

        #expect(coordinator.detailMessages == before)
    }

    @Test("the switching outcome names the contexts, the threshold and the trigger that caused it")
    func switchingOutcomeIsLogged() async throws {
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], rules: [describedRule("Desk", home.id)], settings: testSettings()))
        let coordinator = try #require(harness.coordinator)
        await coordinator.start()
        #expect(coordinator.detailMessages.contains(
            "Switching decision: nothing meets the threshold, active contexts kept; active set unchanged: no context; "
                + "target: no context; threshold 75%; confidences: Home 0%"))

        harness.source.matchingKeys = ["k"]
        await harness.triggers.fire(.networkChange)

        #expect(coordinator.detailMessages.contains(
            "Switching decision: applied; active set changed: no context → Home; target: Home; threshold 75%; "
                + "confidences: Home 90%; trigger: network change"))
    }

    @Test("a smoothed switch logs the pending candidate")
    func smoothingPendingIsLogged() async throws {
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], rules: [describedRule("Desk", home.id)], settings: testSettings(smoothing: true)))
        let coordinator = try #require(harness.coordinator)
        await coordinator.start()

        harness.source.matchingKeys = ["k"]
        await coordinator.tick()

        #expect(coordinator.detailMessages.contains(
            "Switching decision: waiting for smoothing to confirm; active set unchanged: no context; target: Home; "
                + "threshold 75%; confidences: Home 90%; pending activation: Home"))
    }

    @Test("an automatic switch back after a forced context is logged even when the outcome repeats")
    func switchBackAfterForcedContextIsLogged() async throws {
        let work = ContextItem(name: "Work")
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home, work], rules: [describedRule("Desk", home.id)], settings: testSettings()))
        harness.source.matchingKeys = ["k"]
        let coordinator = try #require(harness.coordinator)
        await coordinator.start()
        #expect(coordinator.activeContextIDs == [home.id])

        coordinator.forceContext(work.id)
        let before = coordinator.detailMessages.count
        await harness.triggers.fire(.networkChange)

        #expect(coordinator.activeContextIDs == [home.id])
        let decisions = coordinator.detailMessages.dropFirst(before).filter { $0.hasPrefix("Switching decision: ") }
        #expect(decisions.count == 1)
        let decision = try #require(decisions.first)
        #expect(decision.hasPrefix("Switching decision: applied; active set changed: Work → Home; target: Home; "))
        #expect(decision.hasSuffix("; trigger: network change"))
    }

    enum DecisionScenario: CaseIterable {
        case disabled, sticky, emptyTargetDefault, unchanged, pendingDeactivation
    }

    @Test("each switching reason is logged with its exact line", arguments: DecisionScenario.allCases)
    func switchingReasonLines(scenario: DecisionScenario) async throws {
        let work = ContextItem(name: "Work")
        var settings = testSettings()
        var rules = [describedRule("Desk", home.id)]
        switch scenario {
        case .disabled: settings.enableSwitching = false
        case .emptyTargetDefault:
            settings.useDefaultContext = true
            settings.defaultContextID = home.id
        case .pendingDeactivation:
            settings.switchSmoothing = true
            rules = [Rule(type: KeyedSource.ruleType, objects: [["key": "w"]], contextID: work.id, confidence: 0.9)]
        case .sticky, .unchanged: break
        }
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home, work], rules: rules, settings: settings))
        let coordinator = try #require(harness.coordinator)
        if scenario == .pendingDeactivation {
            coordinator.forceContext(home.id)
            harness.source.matchingKeys = ["w"]
        }
        if scenario == .disabled || scenario == .unchanged {
            harness.source.matchingKeys = ["k"]
        }
        await coordinator.start()
        if scenario == .sticky {
            coordinator.forceContext(home.id)
            coordinator.stickForcedContexts = true
            await coordinator.tick()
        }
        if scenario == .unchanged {
            await coordinator.tick()
        }

        let expected = switch scenario {
        case .disabled:
            "Switching decision: switching is off; active set unchanged: no context; target: Home; threshold 75%; "
                + "confidences: Home 90%, Work 0%"
        case .sticky:
            "Switching decision: forced contexts are kept; active set unchanged: Home; target: no context; "
                + "threshold 75%; confidences: Home 0%, Work 0%"
        case .emptyTargetDefault:
            "Switching decision: nothing meets the threshold, default context applied; active set changed: "
                + "no context → Home; target: no context; threshold 75%; confidences: Home 0%, Work 0%"
        case .unchanged:
            "Switching decision: target already active; active set unchanged: Home; target: Home; threshold 75%; "
                + "confidences: Home 90%, Work 0%"
        case .pendingDeactivation:
            "Switching decision: waiting for smoothing to confirm; active set unchanged: Home; target: Work; "
                + "threshold 75%; confidences: Home 0%, Work 90%; pending activation: Work; pending deactivation: Home"
        }
        let decisions = coordinator.detailMessages.filter { $0.hasPrefix("Switching decision: ") }
        #expect(decisions.last == expected)
    }

    @Test("a clear while running schedules an evaluation that logs the baseline again")
    func clearLogsBaselineAgain() async throws {
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], rules: [describedRule("Desk", home.id)], settings: testSettings()))
        let coordinator = try #require(harness.coordinator)
        await coordinator.start()
        let baseline = coordinator.detailMessages
        #expect(baseline.first == "Snapshot of enabled sources and rules")

        coordinator.clearLog()
        #expect(coordinator.eventLog.entries.isEmpty)
        await harness.scheduler.runAll()

        #expect(coordinator.detailMessages == baseline)
    }

    @Test("a clear or turning the detailed log on while stopped schedules nothing")
    func baselineRequestWhileStoppedSchedulesNothing() async throws {
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], rules: [describedRule("Desk", home.id)], settings: testSettings()))
        let coordinator = try #require(harness.coordinator)

        coordinator.clearLog()
        var settings = coordinator.settings
        settings.detailedLog = true
        coordinator.updateSettings(settings)

        #expect(harness.scheduler.history.isEmpty)
    }

    @Test("turning the detailed log on schedules an evaluation that logs the baseline")
    func enablingDetailedLogLogsBaseline() async throws {
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], rules: [describedRule("Desk", home.id)], settings: testSettings()))
        let coordinator = try #require(harness.coordinator)
        await coordinator.start()
        let before = coordinator.eventLog.entries.count
        var settings = coordinator.settings
        settings.detailedLog = true
        coordinator.updateSettings(settings)
        #expect(coordinator.eventLog.entries.count == before, "nothing is logged synchronously")

        await harness.scheduler.runAll()

        let added = coordinator.eventLog.entries.dropFirst(before).filter(\.detailed).map(\.message)
        #expect(added.first == "Snapshot of enabled sources and rules")
        #expect(added.contains("Source \"Keyed\" status: OK"))
        #expect(added.contains("Rule \"Desk\" (keyed, Home, 90%): does not match"))
        #expect(added.contains { $0.hasPrefix("Switching decision: ") })
    }

    @Test("a removed rule's memo is dropped, so a rule re-added with the same ID gets a fresh line")
    func removedRuleMemoIsDropped() async throws {
        let rule = describedRule("Desk", home.id)
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], rules: [rule], settings: testSettings()))
        let coordinator = try #require(harness.coordinator)
        await coordinator.start()
        let before = coordinator.detailMessages.count

        coordinator.removeRule(rule.id)
        try coordinator.addRule(rule)
        await coordinator.tick()

        let added = Array(coordinator.detailMessages.dropFirst(before))
        #expect(added == ["Rule \"Desk\" (keyed, Home, 90%): does not match"])
    }

    @Test("a disabled rule is not logged; enabling it again gives a fresh line")
    func disabledRuleIsNotLogged() async throws {
        var rule = describedRule("Desk", home.id)
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], rules: [rule], settings: testSettings()))
        let coordinator = try #require(harness.coordinator)
        await coordinator.start()
        rule.enabled = false
        try coordinator.updateRule(rule)
        await coordinator.tick()
        let before = coordinator.detailMessages.count

        rule.enabled = true
        try coordinator.updateRule(rule)
        await coordinator.tick()

        #expect(Array(coordinator.detailMessages.dropFirst(before)) == [
            "Rule \"Desk\" (keyed, Home, 90%): does not match",
        ])
    }

    // MARK: Transitions and action scheduling

    @Test("a transition produces detailed entries for the plan and the planned actions")
    func transitionLogsPlannedActions() async throws {
        let work = ContextItem(name: "Work")
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home, work],
            actions: [
                describedAction("Home out", home.id, when: .departure, delay: 2),
                describedAction("Work in", work.id, delay: 1),
            ],
            settings: testSettings()))
        let coordinator = try #require(harness.coordinator)
        coordinator.forceContext(home.id)
        await harness.scheduler.runAll()
        let before = coordinator.detailMessages.count

        coordinator.forceContext(work.id)

        let added = Array(coordinator.detailMessages.dropFirst(before))
        #expect(added.first == "Transition plan: leaving Home; entering Work; 2 action(s) planned")
        let planned = added.filter { $0.hasPrefix("Planned ") }
        #expect(planned.count == 2)
        #expect(planned.first?.hasPrefix("Planned departure action \"Home out\" (Home), fires in 2 s (job ") == true)
        #expect(planned.last?.hasPrefix("Planned arrival action \"Work in\" (Work), fires in 3 s (job ") == true)
    }

    @Test("a context move produces detailed entries for the planned actions")
    func reparentLogsPlannedActions() async throws {
        let work = ContextItem(name: "Work")
        let office = ContextItem(parentID: home.id, name: "Office")
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home, office, work],
            actions: [
                describedAction("Home out", home.id, when: .departure),
                describedAction("Work in", work.id),
            ],
            settings: testSettings()))
        let coordinator = try #require(harness.coordinator)
        coordinator.forceContext(office.id)
        await harness.scheduler.runAll()
        let before = coordinator.detailMessages.count

        try coordinator.reparentContext(office.id, to: work.id)

        let added = Array(coordinator.detailMessages.dropFirst(before))
        #expect(added.first == "Transition plan: leaving Home; entering Work; 2 action(s) planned")
        #expect(added.contains { $0.hasPrefix("Planned departure action \"Home out\" (Home), fires in 0 s") })
        #expect(added.contains { $0.hasPrefix("Planned arrival action \"Work in\" (Work), fires in 0 s") })
    }

    @Test("an action that was not planned produces a detailed entry with the reason")
    func unplannedActionsAreLogged() async throws {
        var disabled = describedAction("Disabled", home.id)
        disabled.enabled = false
        let invalid = describedAction("Bad delay", home.id, delay: -1)
        let departureOnly = describedAction("Leaving", home.id, when: .departure)
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], actions: [disabled, invalid, departureOnly], settings: testSettings()))
        let coordinator = try #require(harness.coordinator)

        coordinator.forceContext(home.id)

        let unplanned = coordinator.detailMessages.filter { $0.contains("not planned") }
        #expect(unplanned == [
            "Action \"Disabled\" (Home) not planned for arrival: it is disabled",
            "Action \"Bad delay\" (Home) not planned for arrival: its delay is outside 0 s to 86400 s",
            "Action \"Leaving\" (Home) not planned for arrival: it runs on departure only",
        ])
        // The load-time warning about the invalid delay is a normal entry and is not repeated verbatim.
        let warning = "Action \"Bad delay\" has an invalid delay and will not run"
        #expect(coordinator.eventLog.entries.filter { $0.message == warning }.map(\.detailed) == [false])
    }

    @Test("a performed action logs its start with the job and its duration on the coordinator's clock")
    func actionStartAndDurationAreLogged() async throws {
        let clock = SteppingClock()
        var action = ActionItem(type: ClockAdvancingHandler.type, contextID: home.id)
        action.description = "Home in"
        let harness = try CoordinatorHarness(
            configuration: Configuration(contexts: [home], actions: [action], settings: testSettings()),
            extraHandlers: [ClockAdvancingHandler(clock: clock, seconds: 1.5)], now: { clock.now })
        let coordinator = try #require(harness.coordinator)

        coordinator.forceContext(home.id)
        await harness.scheduler.runAll()

        let messages = coordinator.detailMessages
        let planned = try #require(messages.first { $0.hasPrefix("Planned arrival action \"Home in\"") })
        let job = try #require(planned.split(separator: "(job ").last?.dropLast())
        #expect(messages.contains("Arrival action \"Home in\" (Home) started (job \(job))"))
        #expect(messages.contains("Arrival action \"Home in\" (Home) took 1.50 s"))
        // The normal result line is not duplicated as a detailed entry.
        #expect(!messages.contains { $0.contains("performed") })
    }

    @Test("a bounce back that leaves and enters nothing writes no transition plan")
    func bounceBackWritesNoPlan() async throws {
        let work = ContextItem(name: "Work")
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home, work],
            actions: [
                describedAction("Home out", home.id, when: .departure, delay: 1),
                describedAction("Work in", work.id, delay: 1),
            ],
            settings: testSettings()))
        let coordinator = try #require(harness.coordinator)
        coordinator.forceContext(home.id)
        await harness.scheduler.runAll()
        coordinator.forceContext(work.id)
        let before = coordinator.detailMessages.count

        coordinator.forceContext(home.id)

        let added = coordinator.detailMessages.dropFirst(before)
        #expect(added.contains { $0.hasPrefix("Transition plan") } == false)
        #expect(added.contains { $0.hasPrefix("Planned ") } == false)
        #expect(added.contains("Dropped pending arrival action \"Work in\" (Work): Work is no longer active"))
    }

    @Test("a dropped pending action produces a detailed entry naming the action and context")
    func droppedPendingActionIsLogged() async throws {
        let work = ContextItem(name: "Work")
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home, work],
            actions: [describedAction("Work in", work.id, delay: 1)],
            settings: testSettings()))
        let coordinator = try #require(harness.coordinator)
        coordinator.forceContext(home.id)
        await harness.scheduler.runAll()
        coordinator.forceContext(work.id)

        coordinator.forceContext(home.id)

        #expect(coordinator.detailMessages.contains(
            "Dropped pending arrival action \"Work in\" (Work): Work is no longer active"))
    }

    @Test("a pending action of a removed context is dropped with a detailed entry")
    func removedContextPendingActionIsLogged() async throws {
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], actions: [describedAction("Home in", home.id, delay: 1)], settings: testSettings()))
        let coordinator = try #require(harness.coordinator)
        coordinator.forceContext(home.id)

        coordinator.removeContext(home.id)

        #expect(coordinator.detailMessages.contains(
            "Dropped pending arrival action \"Home in\": its context was removed"))
    }

    @Test("a full transition's normal entries are identical with the detailed log on or off")
    func normalEntriesDoNotDependOnSetting() async throws {
        let off = try await normalMessagesOfTransition(detailedLog: false)
        let on = try await normalMessagesOfTransition(detailedLog: true)
        #expect(on == off)
        #expect(off == [
            "Forced Home",
            "Forced Work",
            "Departure action \"Home out\" performed",
            "Arrival action \"Work in\" performed",
        ])
    }

    // MARK: Acceptance

    @Test("a rule-driven switch traces sources, rules, the trigger, the decision, the context and the action")
    func ruleDrivenSwitchTracesEveryCategory() async throws {
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], rules: [describedRule("Desk", home.id)],
            actions: [describedAction("Home in", home.id)], settings: testSettings()))
        let coordinator = try #require(harness.coordinator)
        await coordinator.start()

        harness.source.matchingKeys = ["k"]
        await harness.triggers.fire(.microphoneChange)
        await harness.scheduler.runAll()

        let messages = coordinator.detailMessages
        #expect(messages.contains("Source \"Keyed\" status: OK"))
        #expect(messages.contains("Rule \"Desk\" (keyed, Home, 90%): matches"))
        #expect(messages.contains { $0.hasPrefix("Switching decision: applied; active set changed: no context → Home")
            && $0.hasSuffix("trigger: microphone change") })
        #expect(messages.contains("Transition plan: leaving no context; entering Home; 1 action(s) planned"))
        #expect(messages.contains { $0.hasPrefix("Planned arrival action \"Home in\" (Home), fires in 0 s (job ") })
        #expect(messages.contains { $0.hasPrefix("Arrival action \"Home in\" (Home) started (job ") })
    }

    @Test("a rule-driven run's normal entries are identical with the detailed log on or off")
    func ruleDrivenNormalEntriesDoNotDependOnSetting() async throws {
        let off = try await normalMessagesOfRuleDrivenRun(detailedLog: false)
        let on = try await normalMessagesOfRuleDrivenRun(detailedLog: true)
        #expect(on == off)
        #expect(off.contains("Switched to Home"))
    }

    /// Normal log messages of a run where a rule match switches to Home and runs its arrival action.
    private func normalMessagesOfRuleDrivenRun(detailedLog: Bool) async throws -> [String] {
        var settings = testSettings()
        settings.detailedLog = detailedLog
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], rules: [describedRule("Desk", home.id)],
            actions: [describedAction("Home in", home.id)], settings: settings))
        let coordinator = try #require(harness.coordinator)
        await coordinator.start()
        harness.source.matchingKeys = ["k"]
        await harness.triggers.fire(.microphoneChange)
        await harness.scheduler.runAll()
        return coordinator.eventLog.entries.filter { $0.detailed == false }.map(\.message)
    }

    /// Normal log messages of a scripted run: forced Home, then Work, with actions on both sides.
    private func normalMessagesOfTransition(detailedLog: Bool) async throws -> [String] {
        let work = ContextItem(name: "Work")
        var settings = testSettings()
        settings.detailedLog = detailedLog
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home, work],
            actions: [
                describedAction("Home out", home.id, when: .departure),
                describedAction("Work in", work.id, delay: 1),
            ],
            settings: settings))
        let coordinator = try #require(harness.coordinator)
        coordinator.forceContext(home.id)
        await harness.scheduler.runAll()
        coordinator.forceContext(work.id)
        await harness.scheduler.runAll()
        return coordinator.eventLog.entries.filter { $0.detailed == false }.map(\.message)
    }
}

private extension ControlAppCoordinator {
    /// Messages of the detailed entries, oldest first.
    var detailMessages: [String] {
        eventLog.entries.filter(\.detailed).map(\.message)
    }
}

/// A record action with a user description, so detailed lines name it by that description.
private func describedAction(
    _ description: String, _ contextID: UUID, when: ActionWhen = .arrival, delay: TimeInterval = 0
) -> ActionItem {
    var action = record(description, contextID, when: when, delay: delay)
    action.description = description
    return action
}

/// A keyed rule with a user description, so detailed lines read "Rule \"<description>\" …".
private func describedRule(_ description: String, _ contextID: UUID, negate: Bool = false) -> Rule {
    Rule(type: KeyedSource.ruleType, objects: [["key": "k"]], contextID: contextID, confidence: 0.9,
         description: description, negate: negate)
}
