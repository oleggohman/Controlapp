import Foundation

/// Wording of the coordinator's event log entries, mostly the detailed trace: context and action names,
/// source statuses, rule results, switching decisions and the action plan. Pure formatting; the coordinator
/// keeps the memos and decides when a line is written.
@MainActor
struct DetailedLogText {
    let applications: ApplicationCatalog
    let tree: ContextTree

    /// Name of a context that is not in the tree.
    static let unknownContextName = "unknown context"

    // MARK: Names

    /// "Home, Work" in tree order (of `tree`, else the current tree); "no context" when empty.
    func names(_ ids: Set<UUID>, in tree: ContextTree? = nil) -> String {
        let list = (tree ?? self.tree).contexts.filter { ids.contains($0.id) }.map(\.name)
        return list.isEmpty ? "no context" : list.joined(separator: ", ")
    }

    /// The context's name; "unknown context" when it is not in the tree.
    func contextName(_ id: UUID) -> String {
        tree.context(id)?.name ?? Self.unknownContextName
    }

    /// The action as the actions table names it: its description, else its generated summary (apps by name).
    func label(for action: ActionItem) -> String {
        ActionDisplayText(applications: applications).label(for: action)
    }

    /// "Arrival action "Mute" (Home)", the subject of the lines about an action while it runs.
    func runningAction(_ action: ActionItem, phase: TransitionPhase) -> String {
        "\(Self.phaseTitle(phase)) action \"\(label(for: action))\" (\(contextName(action.contextID)))"
    }

    // MARK: Sources and rules

    /// "Source "Wi-Fi" status: OK (was no data)"; the first status seen for a source has no "was".
    static func sourceStatus(name: String, status: SourceStatus, previous: SourceStatus?) -> String {
        let was = previous.map { " (was \(statusText($0)))" } ?? ""
        return "Source \"\(name)\" status: \(statusText(status))\(was)"
    }

    /// "Rule "Desk" (Monitor, negated, Home, 90%): matches". The result is the effective one, after `negate`.
    /// `sourceName` is the name of the evidence source for the rule's type, nil when none handles it.
    func ruleResult(_ rule: Rule, evaluation: SourceRegistry.RuleEvaluation, sourceName: String?) -> String {
        let display = RuleDisplayText(applications: applications, tree: tree)
        let label = display.storedDescription(of: rule) ?? display.summary(type: rule.type, objects: rule.objects)
        var details = [RuleTypeInfo.info(for: rule.type)?.title ?? rule.type.rawValue]
        if rule.negate { details.append("negated") }
        details.append(contextName(rule.contextID))
        details.append(Self.percent(rule.confidence))
        let result: String
        switch evaluation {
        case .result(let matched): result = matched != rule.negate ? "matches" : "does not match"
        case .unknown(let reason): result = "unknown, " + Self.unknownReason(reason, sourceName: sourceName)
        }
        return "Rule \"\(label)\" (\(details.joined(separator: ", "))): \(result)"
    }

    /// Why a rule has no result, e.g. "source "Wi-Fi" is turned off".
    static func unknownReason(_ reason: SourceRegistry.UnknownReason, sourceName: String?) -> String {
        let source = sourceName.map { "source \"\($0)\"" } ?? "the source"
        switch reason {
        case .noSource: return "no evidence source handles this rule type"
        case .sourceDisabled: return "\(source) is turned off"
        case .noData: return "\(source) has no data"
        case .unauthorized(let text): return "\(source) is not authorized: \(text)"
        case .noObjects: return "the rule has no objects"
        case .noDefiniteAnswer: return "its objects give no definite answer"
        }
    }

    // MARK: Switching

    /// The switching outcome: reason, active set before (`currentActive`) and after, target, threshold,
    /// confidences, pending smoothing candidates and the trigger, if any.
    func switchingDecision(
        _ decision: SwitchingEngine.Decision, currentActive: Set<UUID>, confidences: [UUID: Double],
        threshold: Double, trigger: TriggerEvent?
    ) -> String {
        var parts = ["Switching decision: \(Self.reasonText(decision.reason))"]
        parts.append(decision.changed
            ? "active set changed: \(names(currentActive)) → \(names(decision.newActive))"
            : "active set unchanged: \(names(decision.newActive))")
        parts.append("target: \(names(decision.target))")
        parts.append("threshold \(Self.percent(threshold))")
        let confidenceList = tree.contexts.map { "\($0.name) \(Self.percent(confidences[$0.id] ?? 0))" }
        parts.append("confidences: " + (confidenceList.isEmpty ? "none" : confidenceList.joined(separator: ", ")))
        if !decision.pendingActivate.isEmpty {
            parts.append("pending activation: \(names(decision.pendingActivate))")
        }
        if !decision.pendingDeactivate.isEmpty {
            parts.append("pending deactivation: \(names(decision.pendingDeactivate))")
        }
        if let trigger {
            parts.append("trigger: \(Self.triggerName(trigger))")
        }
        return parts.joined(separator: "; ")
    }

    static func reasonText(_ reason: SwitchingEngine.Reason) -> String {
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

    /// The trigger as the detailed log names it, e.g. "network change".
    static func triggerName(_ event: TriggerEvent) -> String {
        switch event {
        case .wake: "wake"
        case .networkChange: "network change"
        case .applicationLaunched: "application launched"
        case .applicationTerminated: "application terminated"
        case .applicationActivated: "application activated"
        case .microphoneChange: "microphone change"
        }
    }

    // MARK: Action plan

    /// "Transition plan: leaving Work; entering Home; 2 action(s) planned".
    func transitionPlan(
        leaving: Set<UUID>, in oldTree: ContextTree, entering: Set<UUID>, in newTree: ContextTree, count: Int
    ) -> String {
        "Transition plan: leaving \(names(leaving, in: oldTree)); entering \(names(entering, in: newTree)); "
            + "\(count) action(s) planned"
    }

    /// "Planned arrival action "Mute" (Home), fires in 5 s (job 1A2B3C4D)".
    func plannedAction(_ item: ScheduledAction, jobID: UUID) -> String {
        "Planned \(item.phase.rawValue) action \"\(label(for: item.action))\" "
            + "(\(contextName(item.action.contextID))), fires in \(Self.seconds(item.fireAfter)) s "
            + "(job \(Self.jobTag(jobID)))"
    }

    /// Why `action` of `context`, which does not fire in `phase`, is left out of the plan.
    func unplannedAction(_ action: ActionItem, context: ContextItem, phase: TransitionPhase) -> String {
        let reason: String
        if !action.enabled {
            reason = "it is disabled"
        } else if !action.hasValidDelay {
            reason = "its delay is outside 0 s to \(Self.seconds(ActionItem.maximumDelay)) s"
        } else {
            let other: TransitionPhase = phase == .arrival ? .departure : .arrival
            reason = "it runs on \(other.rawValue) only"
        }
        return "Action \"\(label(for: action))\" (\(context.name)) not planned for \(phase.rawValue): \(reason)"
    }

    /// Why a pending action was dropped: its context was removed, is no longer active (arrivals) or is
    /// active again (departures).
    func droppedAction(_ item: ScheduledAction) -> String {
        let prefix = "Dropped pending \(item.phase.rawValue) action \"\(label(for: item.action))\""
        guard tree.contains(item.action.contextID) else { return "\(prefix): its context was removed" }
        let name = contextName(item.action.contextID)
        let reason = item.phase == .arrival ? "\(name) is no longer active" : "\(name) is active again"
        return "\(prefix) (\(name)): \(reason)"
    }

    // MARK: Values

    /// "Arrival" or "Departure".
    static func phaseTitle(_ phase: TransitionPhase) -> String {
        phase.rawValue.capitalized
    }

    /// "90%", clamped like the confidence rings.
    static func percent(_ value: Double) -> String {
        ContextOutlineModel.percentText(value)
    }

    /// "OK", "no data" or "not authorized: <reason>".
    static func statusText(_ status: SourceStatus) -> String {
        switch status {
        case .ok: "OK"
        case .noData: "no data"
        case .unauthorized(let reason): "not authorized: \(reason)"
        }
    }

    /// Short job identifier: the first eight characters of its UUID.
    static func jobTag(_ jobID: UUID) -> String {
        String(jobID.uuidString.prefix(8))
    }

    /// "60" or "0.5": whole seconds without a fraction.
    static func seconds(_ value: TimeInterval) -> String {
        value == value.rounded() && value < 1e15 ? String(Int(value)) : String(value)
    }

    /// "1.50": a measured duration in seconds, two decimals.
    static func duration(_ value: TimeInterval) -> String {
        String(format: "%.2f", value)
    }
}
