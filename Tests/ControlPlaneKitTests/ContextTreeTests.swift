import Foundation
import Testing
@testable import ControlPlaneKit

@Suite("Context tree")
struct ContextTreeTests {
    // Tree used by most tests:
    // home
    // ├── office
    // │   └── desk
    // └── kitchen
    // work
    let home = ContextItem(name: "Home")
    let work = ContextItem(name: "Work")
    var office: ContextItem
    var desk: ContextItem
    var kitchen: ContextItem

    init() {
        office = ContextItem(parentID: home.id, name: "Office")
        desk = ContextItem(parentID: office.id, name: "Desk")
        kitchen = ContextItem(parentID: home.id, name: "Kitchen")
    }

    var tree: ContextTree {
        ContextTree(contexts: [home, office, desk, kitchen, work])
    }

    @Test("Depth is 0 for roots and grows by one per level")
    func depth() {
        #expect(tree.depth(of: home.id) == 0)
        #expect(tree.depth(of: work.id) == 0)
        #expect(tree.depth(of: office.id) == 1)
        #expect(tree.depth(of: kitchen.id) == 1)
        #expect(tree.depth(of: desk.id) == 2)
    }

    @Test("Roots and children keep insertion order")
    func rootsAndChildren() {
        #expect(tree.roots.map(\.id) == [home.id, work.id])
        #expect(tree.children(of: home.id).map(\.id) == [office.id, kitchen.id])
        #expect(tree.children(of: desk.id).isEmpty)
    }

    @Test("Subtree is a pre-order traversal including the node itself")
    func subtree() {
        #expect(tree.subtree(of: home.id) == [home.id, office.id, desk.id, kitchen.id])
        #expect(tree.subtree(of: office.id) == [office.id, desk.id])
        #expect(tree.subtree(of: work.id) == [work.id])
        #expect(tree.subtree(of: UUID()).isEmpty)
    }

    @Test("Ancestors are ordered nearest first and exclude the node")
    func ancestors() {
        #expect(tree.ancestors(of: desk.id) == [office.id, home.id])
        #expect(tree.ancestors(of: home.id).isEmpty)
    }

    @Test("Closure adds all ancestors of every member")
    func closure() {
        #expect(tree.closure([desk.id]) == [desk.id, office.id, home.id])
        #expect(tree.closure([desk.id, work.id]) == [desk.id, office.id, home.id, work.id])
        #expect(tree.closure([]).isEmpty)
    }

    @Test("Reparenting moves a subtree")
    func reparent() throws {
        var tree = self.tree
        try tree.reparent(office.id, to: work.id)
        #expect(tree.depth(of: desk.id) == 2)
        #expect(tree.ancestors(of: desk.id) == [office.id, work.id])
        try tree.reparent(office.id, to: nil)
        #expect(tree.depth(of: office.id) == 0)
    }

    @Test("Reparenting rejects cycles")
    func reparentRejectsCycles() {
        var tree = self.tree
        #expect(throws: ContextTreeError.cycle) { try tree.reparent(home.id, to: desk.id) }
        #expect(throws: ContextTreeError.cycle) { try tree.reparent(office.id, to: office.id) }
        // Tree is unchanged after a rejected move.
        #expect(tree.ancestors(of: desk.id) == [office.id, home.id])
    }

    @Test("Reparenting unknown nodes is rejected")
    func reparentUnknown() {
        var tree = self.tree
        #expect(throws: ContextTreeError.notFound) { try tree.reparent(UUID(), to: nil) }
        #expect(throws: ContextTreeError.notFound) { try tree.reparent(desk.id, to: UUID()) }
    }

    @Test("Adding requires an existing parent and a unique id")
    func add() throws {
        var tree = self.tree
        let child = ContextItem(parentID: work.id, name: "Meeting")
        try tree.add(child)
        #expect(tree.children(of: work.id).map(\.id) == [child.id])
        #expect(throws: ContextTreeError.notFound) { try tree.add(ContextItem(parentID: UUID(), name: "Orphan")) }
        #expect(throws: ContextTreeError.duplicateID) { try tree.add(child) }
    }

    @Test("Update changes attributes and validates parent changes")
    func update() throws {
        var tree = self.tree
        var renamed = desk
        renamed.name = "Standing desk"
        renamed.iconColor = .orange
        try tree.update(renamed)
        #expect(tree.context(desk.id) == renamed)

        var cyclic = home
        cyclic.parentID = desk.id
        #expect(throws: ContextTreeError.cycle) { try tree.update(cyclic) }
        #expect(tree.context(home.id)?.parentID == nil)
        #expect(throws: ContextTreeError.notFound) { try tree.update(ContextItem(name: "Ghost")) }
    }

    @Test("Recursive removal returns all removed ids")
    func remove() {
        var tree = self.tree
        let removed = tree.remove(office.id)
        #expect(removed == [office.id, desk.id])
        #expect(tree.contexts.map(\.id) == [home.id, kitchen.id, work.id])
        #expect(tree.remove(UUID()).isEmpty)
    }

    @Test("Corrupt parent links do not loop forever")
    func corruptCycleIsBounded() {
        var a = ContextItem(name: "A")
        let b = ContextItem(parentID: a.id, name: "B")
        a.parentID = b.id
        let tree = ContextTree(contexts: [a, b])
        #expect(tree.ancestors(of: a.id).count <= 2)
        _ = tree.depth(of: b.id)
        _ = tree.closure([a.id])
    }

    @Test("Nodes with a missing parent behave as roots")
    func danglingParent() {
        let orphan = ContextItem(parentID: UUID(), name: "Orphan")
        let tree = ContextTree(contexts: [orphan])
        #expect(tree.depth(of: orphan.id) == 0)
        #expect(tree.roots.map(\.id) == [orphan.id])
    }
}
