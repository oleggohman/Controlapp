import Foundation

public enum ContextTreeError: Error, Equatable, Sendable {
    case notFound
    case duplicateID
    case cycle
}

/// Parent/child view over a flat list of contexts. Order of `contexts` is preserved
/// and defines sibling order. Nodes whose parent is missing are treated as roots.
public struct ContextTree: Hashable, Sendable {
    public private(set) var contexts: [ContextItem]

    public init(contexts: [ContextItem] = []) {
        self.contexts = contexts
    }

    public func context(_ id: UUID) -> ContextItem? {
        contexts.first { $0.id == id }
    }

    public func contains(_ id: UUID) -> Bool {
        context(id) != nil
    }

    /// Top-level contexts (no parent, or parent not present).
    public var roots: [ContextItem] {
        contexts.filter { item in
            guard let parentID = item.parentID else { return true }
            return !contains(parentID)
        }
    }

    public func children(of id: UUID) -> [ContextItem] {
        contexts.filter { $0.parentID == id && $0.id != id }
    }

    /// Ancestors ordered nearest first, excluding `id`. Bounded against corrupt cyclic data.
    public func ancestors(of id: UUID) -> [UUID] {
        var result: [UUID] = []
        var visited: Set<UUID> = [id]
        var current = context(id)?.parentID
        while let parentID = current, contains(parentID), visited.insert(parentID).inserted {
            result.append(parentID)
            current = context(parentID)?.parentID
        }
        return result
    }

    /// 0 for roots.
    public func depth(of id: UUID) -> Int {
        ancestors(of: id).count
    }

    /// Pre-order traversal starting with `id` itself; empty if `id` is unknown.
    public func subtree(of id: UUID) -> [UUID] {
        guard contains(id) else { return [] }
        var result: [UUID] = []
        var visited: Set<UUID> = []
        func visit(_ node: UUID) {
            guard visited.insert(node).inserted else { return }
            result.append(node)
            for child in children(of: node) { visit(child.id) }
        }
        visit(id)
        return result
    }

    /// `ids` plus all their ancestors.
    public func closure(_ ids: Set<UUID>) -> Set<UUID> {
        ids.reduce(into: ids) { result, id in
            result.formUnion(ancestors(of: id))
        }
    }

    /// Appends a context. Its parent (if any) must exist and its id must be unique.
    public mutating func add(_ item: ContextItem) throws {
        guard !contains(item.id) else { throw ContextTreeError.duplicateID }
        if let parentID = item.parentID, !contains(parentID) { throw ContextTreeError.notFound }
        contexts.append(item)
    }

    /// Replaces a context's attributes. Parent changes go through `reparent` for cycle checks.
    public mutating func update(_ item: ContextItem) throws {
        guard let index = contexts.firstIndex(where: { $0.id == item.id }) else { throw ContextTreeError.notFound }
        if item.parentID != contexts[index].parentID {
            try reparent(item.id, to: item.parentID)
        }
        var updated = item
        updated.parentID = contexts[index].parentID
        contexts[index] = updated
    }

    /// Moves `id` under `newParent` (`nil` = top level). Rejects moves into its own subtree.
    public mutating func reparent(_ id: UUID, to newParent: UUID?) throws {
        guard let index = contexts.firstIndex(where: { $0.id == id }) else { throw ContextTreeError.notFound }
        if let newParent {
            guard contains(newParent) else { throw ContextTreeError.notFound }
            if subtree(of: id).contains(newParent) { throw ContextTreeError.cycle }
        }
        contexts[index].parentID = newParent
    }

    /// Removes `id` and its whole subtree; returns the removed ids in pre-order (empty if unknown).
    @discardableResult
    public mutating func remove(_ id: UUID) -> [UUID] {
        let removed = subtree(of: id)
        let removedSet = Set(removed)
        contexts.removeAll { removedSet.contains($0.id) }
        return removed
    }
}
