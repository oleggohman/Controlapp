import Foundation
import Testing
@testable import ControlAppKit

@Suite("Transition planner")
struct TransitionPlannerTests {
    // Tree: home → home/office → home/office/desk; home → home/kitchen; work (root).
    let home = ContextItem(name: "Home")
    let office: ContextItem
    let desk: ContextItem
    let kitchen: ContextItem
    let work = ContextItem(name: "Work")
    let tree: ContextTree

    init() {
        office = ContextItem(parentID: home.id, name: "Office")
        desk = ContextItem(parentID: office.id, name: "Desk")
        kitchen = ContextItem(parentID: home.id, name: "Kitchen")
        tree = ContextTree(contexts: [home, office, desk, kitchen, work])
    }

    private func action(
        _ context: ContextItem, _ when: ActionWhen, delay: TimeInterval = 0, enabled: Bool = true, _ label: String
    ) -> ActionItem {
        ActionItem(type: "test", contextID: context.id, when: when, delay: delay, enabled: enabled, description: label)
    }

    private func labels(_ plan: [ScheduledAction]) -> [String] {
        plan.map(\.action.description)
    }

    @Test("Sibling switch does not depart or re-arrive the shared ancestor")
    func siblingSwitch() {
        let actions = [
            action(home, .both, "home"),
            action(office, .departure, "office-out"),
            action(kitchen, .arrival, "kitchen-in"),
        ]
        let plan = TransitionPlanner.plan(fromActive: [office.id], toActive: [kitchen.id], tree: tree, actions: actions)
        #expect(labels(plan) == ["office-out", "kitchen-in"])
        #expect(plan.map(\.phase) == [.departure, .arrival])
    }

    @Test("Departures run deepest first, arrivals shallowest first")
    func walkOrder() {
        let actions = [
            action(home, .both, "home"),
            action(office, .both, "office"),
            action(desk, .both, "desk"),
            action(work, .both, "work"),
        ]
        let leave = TransitionPlanner.plan(fromActive: [desk.id], toActive: [work.id], tree: tree, actions: actions)
        #expect(labels(leave) == ["desk", "office", "home", "work"])
        #expect(leave.map(\.phase) == [.departure, .departure, .departure, .arrival])

        let enter = TransitionPlanner.plan(fromActive: [work.id], toActive: [desk.id], tree: tree, actions: actions)
        #expect(labels(enter) == ["work", "home", "office", "desk"])
    }

    @Test("Multi mode keeps an ancestor shared with another still-active context")
    func multiModeSharedAncestor() {
        let actions = [
            action(home, .both, "home"),
            action(office, .both, "office"),
            action(kitchen, .both, "kitchen"),
            action(work, .both, "work"),
        ]
        let plan = TransitionPlanner.plan(
            fromActive: [office.id, kitchen.id], toActive: [kitchen.id, work.id], tree: tree, actions: actions)
        #expect(labels(plan) == ["office", "work"])
        #expect(plan.map(\.phase) == [.departure, .arrival])
    }

    @Test("Phase filtering: .both fires in either phase, arrival/departure only in their own")
    func phaseFiltering() {
        let actions = [
            action(work, .arrival, "work-in"),
            action(work, .departure, "work-out"),
            action(work, .both, "work-both"),
            action(home, .arrival, "home-in"),
            action(home, .departure, "home-out"),
            action(home, .both, "home-both"),
        ]
        let plan = TransitionPlanner.plan(fromActive: [work.id], toActive: [home.id], tree: tree, actions: actions)
        #expect(labels(plan) == ["work-out", "work-both", "home-in", "home-both"])
    }

    @Test("Disabled actions are skipped")
    func disabledSkipped() {
        let actions = [
            action(work, .departure, enabled: false, "off"),
            action(home, .arrival, "on"),
            action(home, .arrival, enabled: false, "off-too"),
        ]
        let plan = TransitionPlanner.plan(fromActive: [work.id], toActive: [home.id], tree: tree, actions: actions)
        #expect(labels(plan) == ["on"])
    }

    @Test("Departure actions are sorted by delay descending and fire at their own delay")
    func departureDelaysDescending() {
        let actions = [
            action(desk, .departure, delay: 1, "d1"),
            action(office, .departure, delay: 5, "d5"),
            action(home, .departure, delay: 3, "d3"),
        ]
        let plan = TransitionPlanner.plan(fromActive: [desk.id], toActive: [], tree: tree, actions: actions)
        #expect(labels(plan) == ["d5", "d3", "d1"])
        #expect(plan.map(\.fireAfter) == [5, 3, 1])
    }

    @Test("Arrival actions sort ascending and are offset by the largest departure delay")
    func arrivalsOffsetByMaxDelay() {
        let actions = [
            action(work, .departure, delay: 2, "out2"),
            action(work, .departure, delay: 4, "out4"),
            action(office, .arrival, delay: 0, "in0"),
            action(home, .arrival, delay: 3, "in3"),
            action(desk, .arrival, delay: 1, "in1"),
        ]
        let plan = TransitionPlanner.plan(fromActive: [work.id], toActive: [desk.id], tree: tree, actions: actions)
        #expect(labels(plan) == ["out4", "out2", "in0", "in1", "in3"])
        #expect(plan.map(\.fireAfter) == [4, 2, 4, 5, 7])
    }

    @Test("Equal delays keep the tree walk order")
    func equalDelaysStable() {
        let actions = [
            action(home, .both, delay: 2, "home"),
            action(desk, .both, delay: 2, "desk"),
            action(office, .both, delay: 2, "office"),
        ]
        let leave = TransitionPlanner.plan(fromActive: [desk.id], toActive: [], tree: tree, actions: actions)
        #expect(labels(leave) == ["desk", "office", "home"])
        let enter = TransitionPlanner.plan(fromActive: [], toActive: [desk.id], tree: tree, actions: actions)
        #expect(labels(enter) == ["home", "office", "desk"])
    }

    @Test("From no context: everything is an arrival, starting without offset")
    func fromNothing() {
        let actions = [
            action(office, .both, delay: 1, "office"),
            action(home, .arrival, "home"),
            action(home, .departure, "home-out"),
        ]
        let plan = TransitionPlanner.plan(fromActive: [], toActive: [office.id], tree: tree, actions: actions)
        #expect(labels(plan) == ["home", "office"])
        #expect(plan.allSatisfy { $0.phase == .arrival })
        #expect(plan.map(\.fireAfter) == [0, 1])
    }

    @Test("Actions with a negative, non-finite or absurdly long delay are skipped")
    func invalidDelaysSkipped() {
        let actions = [
            action(office, .departure, delay: .nan, "out-nan"),
            action(office, .departure, delay: 1e19, "out-huge"),
            action(office, .departure, delay: -3, "out-negative"),
            action(office, .departure, delay: 1, "out-ok"),
            action(kitchen, .arrival, delay: .infinity, "in-infinite"),
            action(kitchen, .arrival, "in-ok"),
        ]
        let plan = TransitionPlanner.plan(fromActive: [office.id], toActive: [kitchen.id], tree: tree, actions: actions)
        #expect(labels(plan) == ["out-ok", "in-ok"])
        #expect(plan.map(\.fireAfter) == [1, 1])
    }

    @Test("No change produces an empty plan")
    func noChange() {
        let actions = [action(home, .both, "home"), action(office, .both, "office")]
        #expect(TransitionPlanner.plan(fromActive: [office.id], toActive: [office.id], tree: tree, actions: actions).isEmpty)
        #expect(TransitionPlanner.plan(fromActive: [], toActive: [], tree: tree, actions: actions).isEmpty)
    }

    @Test("Moving to a descendant only arrives at the new nodes")
    func moveToDescendant() {
        let actions = [action(home, .both, "home"), action(office, .both, "office"), action(desk, .both, "desk")]
        let plan = TransitionPlanner.plan(fromActive: [home.id], toActive: [desk.id], tree: tree, actions: actions)
        #expect(labels(plan) == ["office", "desk"])
        #expect(plan.allSatisfy { $0.phase == .arrival })
    }
}
