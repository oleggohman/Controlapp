import Foundation

/// Decides which contexts should be active after each evaluation.
///
/// Set-based for both single and multiple active-context modes:
/// - switching disabled or sticky forced contexts → no change;
/// - target = most confident context (single) or every context (multi) meeting the minimum confidence;
/// - empty target falls back to the default context immediately (bypasses smoothing), otherwise keeps current;
/// - with smoothing, a change is applied only for elements that are candidates in two consecutive cycles.
public struct SwitchingEngine: Hashable, Sendable {
    /// Why an evaluation produced its `newActive` set.
    public enum Reason: Hashable, Sendable {
        /// Automatic switching is turned off.
        case disabled
        /// Manually forced contexts are stuck.
        case sticky
        /// Nothing met the minimum confidence; the default context was applied.
        case emptyTargetDefault
        /// Nothing met the minimum confidence and there is no usable default; the active set is kept.
        case emptyTargetKeep
        /// The target differs from the active set, but no change is confirmed yet (smoothing).
        case smoothingPending
        /// The active set changed. With smoothing, other contexts may still be pending
        /// (see `Decision.pendingActivate` / `pendingDeactivate`): a mixed outcome.
        case applied
        /// The target already equals the active set.
        case unchanged
    }

    /// Result of one evaluation.
    public struct Decision: Hashable, Sendable {
        public var newActive: Set<UUID>
        /// True when `newActive` differs from the active set passed in.
        public var changed: Bool
        /// Contexts that meet the minimum confidence (the most confident one in single mode). Computed for
        /// every reason, also when switching is disabled or sticky, so the caller can show what was blocked.
        public var target: Set<UUID>
        public var reason: Reason
        /// Activation candidates still waiting for a confirming cycle after this evaluation.
        public var pendingActivate: Set<UUID>
        /// Deactivation candidates still waiting for a confirming cycle after this evaluation.
        public var pendingDeactivate: Set<UUID>

        public init(
            newActive: Set<UUID>,
            changed: Bool,
            target: Set<UUID>,
            reason: Reason,
            pendingActivate: Set<UUID> = [],
            pendingDeactivate: Set<UUID> = []
        ) {
            self.newActive = newActive
            self.changed = changed
            self.target = target
            self.reason = reason
            self.pendingActivate = pendingActivate
            self.pendingDeactivate = pendingDeactivate
        }
    }

    /// Contexts that became activation candidates in the previous cycle and are not yet applied.
    public private(set) var pendingActivate: Set<UUID> = []
    /// Contexts that became deactivation candidates in the previous cycle and are not yet applied.
    public private(set) var pendingDeactivate: Set<UUID> = []
    /// 0 when nothing is pending, 1 while waiting for a second confirming cycle.
    public private(set) var smoothCounter = 0

    public init() {}

    /// Forgets all pending smoothing candidates.
    public mutating func reset() {
        pendingActivate = []
        pendingDeactivate = []
        smoothCounter = 0
    }

    /// - Parameters:
    ///   - guesses: confidence per known context (see `ConfidenceEngine`).
    ///   - currentActive: contexts active before this evaluation.
    ///   - settings: switching preferences.
    ///   - isSticky: true while manually forced contexts are stuck.
    public mutating func evaluate(
        guesses: [UUID: Double],
        currentActive: Set<UUID>,
        settings: Settings,
        isSticky: Bool = false
    ) -> Decision {
        let target = targetSet(guesses: guesses, currentActive: currentActive, settings: settings)
        func kept(_ reason: Reason) -> Decision {
            Decision(newActive: currentActive, changed: false, target: target, reason: reason)
        }
        guard settings.enableSwitching else {
            reset()
            return kept(.disabled)
        }
        guard !isSticky else {
            reset()
            return kept(.sticky)
        }

        if target.isEmpty {
            reset()
            // Default context: applied directly, no smoothing. Ignored when it is not a known context.
            if settings.useDefaultContext, let defaultID = settings.defaultContextID, guesses[defaultID] != nil {
                let newActive: Set<UUID> = [defaultID]
                return Decision(newActive: newActive, changed: newActive != currentActive, target: target,
                                reason: .emptyTargetDefault)
            }
            return kept(.emptyTargetKeep)
        }

        guard settings.switchSmoothing else {
            reset()
            return decision(target, target: target, from: currentActive)
        }

        let toActivate = target.subtracting(currentActive)
        let toDeactivate = currentActive.subtracting(target)
        let confirmedActivate = toActivate.intersection(pendingActivate)
        var confirmedDeactivate = toDeactivate.intersection(pendingDeactivate)
        pendingActivate = toActivate.subtracting(confirmedActivate)
        pendingDeactivate = toDeactivate.subtracting(confirmedDeactivate)

        if !settings.allowMultipleActiveContexts, !toActivate.isEmpty, confirmedActivate.isEmpty {
            // Single mode: never drop the current context unless its replacement is confirmed too. With no
            // replacement on the way (the target is already active) extra contexts are dropped normally.
            pendingDeactivate.formUnion(confirmedDeactivate)
            confirmedDeactivate = []
        }

        smoothCounter = pendingActivate.isEmpty && pendingDeactivate.isEmpty ? 0 : 1
        let newActive = currentActive.subtracting(confirmedDeactivate).union(confirmedActivate)
        return decision(newActive, target: target, from: currentActive)
    }

    /// Builds the outcome of a non-empty target: `applied` when the active set changes, else
    /// `smoothingPending` while candidates wait, else `unchanged`. Carries the current pending sets.
    private func decision(_ newActive: Set<UUID>, target: Set<UUID>, from currentActive: Set<UUID>) -> Decision {
        let changed = newActive != currentActive
        let pending = !pendingActivate.isEmpty || !pendingDeactivate.isEmpty
        let reason: Reason = changed ? .applied : (pending ? .smoothingPending : .unchanged)
        return Decision(newActive: newActive, changed: changed, target: target, reason: reason,
                        pendingActivate: pendingActivate, pendingDeactivate: pendingDeactivate)
    }

    private func targetSet(guesses: [UUID: Double], currentActive: Set<UUID>, settings: Settings) -> Set<UUID> {
        let qualifying = guesses.filter { $0.value >= settings.minimumConfidence }
        if settings.allowMultipleActiveContexts {
            return Set(qualifying.keys)
        }
        guard let best = qualifying.values.max() else { return [] }
        let winners = qualifying.filter { $0.value == best }.map(\.key)
        // Ties: keep a currently active winner, otherwise pick deterministically.
        if let current = winners.first(where: currentActive.contains) {
            return [current]
        }
        return [winners.min { $0.uuidString < $1.uuidString }!]
    }
}
