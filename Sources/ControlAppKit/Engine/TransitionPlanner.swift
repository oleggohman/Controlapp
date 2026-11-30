import Foundation

/// Phase of a context transition in which a scheduled action fires.
public enum TransitionPhase: String, Hashable, Sendable {
    case departure
    case arrival
}

/// An action to perform `fireAfter` seconds after the transition starts.
public struct ScheduledAction: Hashable, Sendable {
    public var action: ActionItem
    public var phase: TransitionPhase
    public var fireAfter: TimeInterval

    public init(action: ActionItem, phase: TransitionPhase, fireAfter: TimeInterval) {
        self.action = action
        self.phase = phase
        self.fireAfter = fireAfter
    }
}

/// Turns a change of the active context set into an ordered list of actions.
///
/// - Contexts left are `closure(old) − closure(new)` walked deepest first; contexts entered are
///   `closure(new) − closure(old)` walked shallowest first (closure = set plus ancestors), so a
///   shared ancestor is neither departed nor re-entered.
/// - Departure actions are sorted by delay descending, each firing at its own delay.
/// - Arrival actions start after the largest departure delay, sorted by delay ascending.
/// - Ties keep the tree walk order (then the order of `actions`). Disabled actions and actions whose
///   delay is negative, not finite or longer than `ActionItem.maximumDelay` are skipped.
public enum TransitionPlanner {
    public static func plan(
        fromActive: Set<UUID>,
        toActive: Set<UUID>,
        tree: ContextTree,
        actions: [ActionItem]
    ) -> [ScheduledAction] {
        let oldClosure = tree.closure(fromActive)
        let newClosure = tree.closure(toActive)
        return plan(leaving: oldClosure.subtracting(newClosure), in: tree,
                    entering: newClosure.subtracting(oldClosure), in: tree, actions: actions)
    }

    /// Plans leaving and entering explicit context sets. The two trees differ when the tree itself was
    /// edited (a context moved): departures walk the tree as it was, arrivals the tree as it is now.
    public static func plan(
        leaving: Set<UUID>,
        in oldTree: ContextTree,
        entering: Set<UUID>,
        in newTree: ContextTree,
        actions: [ActionItem]
    ) -> [ScheduledAction] {
        let departed = walkOrder(leaving, tree: oldTree, deepestFirst: true)
        let arrived = walkOrder(entering, tree: newTree, deepestFirst: false)

        let departures = collect(actions, contexts: departed, phase: .departure)
            .stableSorted { $0.delay > $1.delay }
        let maxDelay = departures.first?.delay ?? 0
        let arrivals = collect(actions, contexts: arrived, phase: .arrival)
            .stableSorted { $0.delay < $1.delay }

        return departures.map { ScheduledAction(action: $0, phase: .departure, fireAfter: $0.delay) }
            + arrivals.map { ScheduledAction(action: $0, phase: .arrival, fireAfter: maxDelay + $0.delay) }
    }

    /// Orders contexts by depth, breaking ties by their position in the tree (unknown ids last, by uuid).
    private static func walkOrder(_ ids: Set<UUID>, tree: ContextTree, deepestFirst: Bool) -> [UUID] {
        let position = Dictionary(
            tree.contexts.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { first, _ in first })
        return ids.sorted { lhs, rhs in
            let lhsDepth = tree.depth(of: lhs)
            let rhsDepth = tree.depth(of: rhs)
            if lhsDepth != rhsDepth { return deepestFirst ? lhsDepth > rhsDepth : lhsDepth < rhsDepth }
            let lhsPosition = position[lhs] ?? Int.max
            let rhsPosition = position[rhs] ?? Int.max
            if lhsPosition != rhsPosition { return lhsPosition < rhsPosition }
            return lhs.uuidString < rhs.uuidString
        }
    }

    /// Enabled actions of `contexts` that fire in `phase`, grouped in context order.
    private static func collect(_ actions: [ActionItem], contexts: [UUID], phase: TransitionPhase) -> [ActionItem] {
        contexts.flatMap { contextID in
            actions.filter { $0.contextID == contextID && $0.fires(in: phase) }
        }
    }
}

extension ActionItem {
    /// Whether the action may run in `phase`: enabled, with a valid delay, and set to fire in that phase.
    func fires(in phase: TransitionPhase) -> Bool {
        guard enabled, hasValidDelay else { return false }
        switch when {
        case .both: return true
        case .arrival: return phase == .arrival
        case .departure: return phase == .departure
        }
    }
}

private extension Array {
    /// Sort that preserves the relative order of equal elements.
    func stableSorted(by areInIncreasingOrder: (Element, Element) -> Bool) -> [Element] {
        enumerated()
            .sorted { lhs, rhs in
                if areInIncreasingOrder(lhs.element, rhs.element) { return true }
                if areInIncreasingOrder(rhs.element, lhs.element) { return false }
                return lhs.offset < rhs.offset
            }
            .map(\.element)
    }
}
