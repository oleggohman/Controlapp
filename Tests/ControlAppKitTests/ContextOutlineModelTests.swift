import Foundation
import Testing
@testable import ControlAppKit

@Suite("ContextOutlineModel")
@MainActor
struct ContextOutlineModelTests {
    let home = ContextItem(name: "Home", iconColor: .blue)
    let work = ContextItem(name: "Work", iconColor: .purple)
    var office: ContextItem { ContextItem(id: officeID, parentID: work.id, name: "Office", iconColor: .pink) }
    var desk: ContextItem { ContextItem(id: deskID, parentID: officeID, name: "Desk", iconColor: .orange) }
    let officeID = UUID()
    let deskID = UUID()

    private func makeModel(
        contexts: [ContextItem]? = nil, rules: [Rule] = [], actions: [ActionItem] = []
    ) throws -> (CoordinatorHarness, ContextOutlineModel) {
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: contexts ?? [home, work, office, desk], rules: rules, actions: actions, settings: Settings()))
        return (harness, ContextOutlineModel(coordinator: harness.coordinator))
    }

    private func keyed(_ key: String, _ contextID: UUID, confidence: Double = 0.9) -> Rule {
        Rule(type: KeyedSource.ruleType, objects: [["key": key]], contextID: contextID, confidence: confidence)
    }

    private func action(_ contextID: UUID) -> ActionItem {
        ActionItem(type: RecordingActionHandler.type, objects: [["name": "a"]], contextID: contextID)
    }

    // MARK: Outline

    @Test("rows flatten the tree in pre-order with depth and indent")
    func flattening() throws {
        let (_, model) = try makeModel()
        #expect(model.rows.map(\.id) == [home.id, work.id, officeID, deskID])
        #expect(model.rows.map(\.name) == ["Home", "Work", "Office", "Desk"])
        #expect(model.rows.map(\.depth) == [0, 0, 1, 2])
        let step = ContextOutlineModel.indentStep
        #expect(model.rows.map(\.indent) == [0, 0, step, 2 * step])
        #expect(model.rows.map(\.hasChildren) == [false, true, true, false])
        #expect(model.rows.map(\.iconColor) == [.blue, .purple, .pink, .orange])
    }

    @Test("children are listed under their parent even when stored before it")
    func childBeforeParent() throws {
        let (_, model) = try makeModel(contexts: [desk, office, work, home])
        #expect(model.rows.map(\.name) == ["Work", "Office", "Desk", "Home"])
    }

    @Test("an empty tree has no rows")
    func emptyTree() throws {
        let (_, model) = try makeModel(contexts: [])
        #expect(model.rows.isEmpty)
    }

    @Test("rows carry live confidence and active state")
    func confidenceAndActive() async throws {
        var settings = Settings()
        settings.switchSmoothing = false
        settings.minimumConfidence = 0.5
        settings.enabledSources = ["keyed", .contextEvidence]
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home, work, office], rules: [keyed("w", work.id, confidence: 0.854)], settings: settings))
        let model = ContextOutlineModel(coordinator: harness.coordinator)
        harness.source.matchingKeys = ["w"]
        await harness.coordinator.tick()

        let rows = Dictionary(uniqueKeysWithValues: model.rows.map { ($0.id, $0) })
        #expect(abs((rows[work.id]?.confidence ?? 0) - 0.854) < 1e-9)
        #expect(rows[work.id]?.confidenceText == "85%")
        #expect(rows[home.id]?.confidence == 0)
        #expect(rows[home.id]?.confidenceText == "0%")
        // Office inherits Work's evidence with a 3 % depth decay.
        #expect(rows[officeID]?.confidenceText == "83%")
        #expect(rows[work.id]?.isActive == true)
        #expect(rows[home.id]?.isActive == false)
    }

    @Test("confidence percentages are rounded and clamped", arguments: [
        (0.0, "0%"), (0.004, "0%"), (0.005, "1%"), (0.5, "50%"), (0.996, "100%"), (1.0, "100%"),
        (1.7, "100%"), (-0.2, "0%"), (Double.nan, "0%"), (Double.infinity, "100%"), (-Double.infinity, "0%"),
    ])
    func percentText(value: Double, expected: String) {
        #expect(ContextOutlineModel.percentText(value) == expected)
    }

    @Test("forced contexts are flagged")
    func forced() throws {
        let (harness, model) = try makeModel()
        harness.coordinator.forceContext(officeID)
        let row = model.rows.first { $0.id == officeID }
        #expect(row?.isForced == true)
        #expect(row?.isActive == true)
        #expect(model.rows.first { $0.id == work.id }?.isActive == false)
    }

    // MARK: Rings

    /// Harness with a keyed source whose matching keys drive evaluation (no smoothing).
    private func makeEvaluatingModel(
        contexts: [ContextItem]? = nil, rules: [Rule], threshold: Double = 0.75, multiple: Bool = false
    ) throws -> (CoordinatorHarness, ContextOutlineModel) {
        var settings = Settings()
        settings.switchSmoothing = false
        settings.minimumConfidence = threshold
        settings.allowMultipleActiveContexts = multiple
        settings.enabledSources = ["keyed", .contextEvidence]
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: contexts ?? [home, work, office, desk], rules: rules, settings: settings))
        return (harness, ContextOutlineModel(coordinator: harness.coordinator))
    }

    private func entries(_ model: ContextOutlineModel) -> [UUID: ContextRingEntry] {
        Dictionary(uniqueKeysWithValues: model.allRingEntries.map { ($0.id, $0) })
    }

    @Test("ring entries follow the outline pre-order with ancestor titles and colours")
    func ringEntriesPreOrder() throws {
        let (_, model) = try makeModel(contexts: [desk, office, work, home])
        let ring = model.ringEntries(limit: 10)
        #expect(ring.visible.map(\.id) == [work.id, officeID, deskID, home.id])
        #expect(ring.visible.map(\.name) == ["Work", "Office", "Desk", "Home"])
        #expect(ring.visible.map(\.title) == ["Work", "Work › Office", "Work › Office › Desk", "Home"])
        #expect(ring.visible.map(\.iconColor) == [.purple, .pink, .orange, .blue])
        #expect(ring.overflow.isEmpty)
    }

    @Test("allRingEntries pairs one entry with each outline row, in the same order and depth")
    func allRingEntriesMatchRows() throws {
        let (_, model) = try makeModel(contexts: [desk, office, work, home])
        let rows = model.rows
        let entries = model.allRingEntries
        #expect(entries.map(\.id) == rows.map(\.id))
        #expect(entries.map(\.depth) == rows.map(\.depth))
    }

    @Test("the strip's overflow button counts the contexts past the limit")
    func overflowButtonTitle() throws {
        let (_, model) = try makeModel()
        #expect(model.ringEntries(limit: 1).overflowButtonTitle == "+3 more contexts")
        #expect(model.ringEntries(limit: 3).overflowButtonTitle == "+1 more contexts")
    }

    @Test("the outline footer names the switching threshold")
    func thresholdFooterText() throws {
        var settings = Settings()
        settings.minimumConfidence = 0.65
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], rules: [], actions: [], settings: settings))
        let model = ContextOutlineModel(coordinator: harness.coordinator)
        #expect(model.thresholdFooterText == "A context switches on at 65% confidence. Drag a context onto another "
                + "to nest it, or onto the column header to move it to the top level.")
    }

    @Test("switching state and the active chip's VoiceOver label")
    func switchingAndActiveChip() throws {
        var settings = Settings()
        settings.enableSwitching = false
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home], rules: [], actions: [], settings: settings))
        let model = ContextOutlineModel(coordinator: harness.coordinator)
        #expect(model.isSwitchingEnabled == false)
        #expect(model.activeChipAccessibilityLabel == "Active context: No context")
        let (_, enabled) = try makeModel()
        #expect(enabled.isSwitchingEnabled)
    }

    @Test("limit splits the entries into visible and overflow, both in pre-order")
    func ringEntriesLimit() throws {
        let (_, model) = try makeModel()
        let ring = model.ringEntries(limit: 3)
        #expect(ring.visible.map(\.id) == [home.id, work.id, officeID])
        #expect(ring.overflow.map(\.id) == [deskID])

        let exact = model.ringEntries(limit: 4)
        #expect(exact.visible.count == 4)
        #expect(exact.overflow.isEmpty)
    }

    @Test("a zero or negative limit puts every entry in overflow", arguments: [0, -3])
    func ringEntriesNonPositiveLimit(limit: Int) throws {
        let (_, model) = try makeModel()
        let ring = model.ringEntries(limit: limit)
        #expect(ring.visible.isEmpty)
        #expect(ring.overflow.map(\.id) == [home.id, work.id, officeID, deskID])
    }

    @Test("forced beats active, active parents come next, then the threshold decides")
    func ringStatePrecedence() async throws {
        // Only Home qualifies by evaluation. Forcing Office afterwards makes it forced and Work its active parent.
        let (harness, model) = try makeEvaluatingModel(
            rules: [keyed("h", home.id, confidence: 0.8), keyed("d", deskID, confidence: 0.6)], threshold: 0.75)
        harness.source.matchingKeys = ["h", "d"]
        await harness.coordinator.tick()

        var rings = entries(model)
        #expect(rings[home.id]?.state == .active)
        #expect(rings[home.id]?.isActive == true)
        #expect(rings[work.id]?.state == .belowThreshold)
        #expect(rings[officeID]?.state == .belowThreshold)
        #expect(rings[deskID]?.state == .belowThreshold)

        harness.coordinator.forceContext(officeID)
        rings = entries(model)
        #expect(rings[officeID]?.state == .forced)
        #expect(rings[officeID]?.isForced == true)
        #expect(rings[officeID]?.isActive == true)
        #expect(rings[work.id]?.state == .activeParent)
        #expect(rings[work.id]?.isActive == false)
        // Desk is below Office and not active itself: the threshold decides.
        #expect(rings[deskID]?.state == .belowThreshold)
        // Home lost its active state to the forced context but still scores 0.8 >= 0.75.
        #expect(rings[home.id]?.state == .aboveThreshold)
    }

    @Test("an active parent wins over its own above-threshold confidence")
    func ringActiveParentBeatsThreshold() async throws {
        let (harness, model) = try makeEvaluatingModel(rules: [keyed("w", work.id, confidence: 0.9)], threshold: 0.75)
        harness.source.matchingKeys = ["w"]
        await harness.coordinator.tick()
        try #require(entries(model)[work.id]?.state == .active)

        harness.coordinator.forceContext(officeID)
        let workRing = try #require(entries(model)[work.id])
        #expect(workRing.confidence >= 0.75, "Work still scores above the threshold")
        #expect(workRing.state == .activeParent)
    }

    @Test("confidence at the threshold counts as above it, like the switching engine")
    func ringThresholdBoundary() async throws {
        let (harness, model) = try makeEvaluatingModel(
            rules: [keyed("h", home.id, confidence: 0.9), keyed("w", work.id, confidence: 0.75)], threshold: 0.75)
        harness.source.matchingKeys = ["h", "w"]
        await harness.coordinator.tick()

        let rings = entries(model)
        #expect(rings[home.id]?.state == .active)
        #expect(rings[work.id]?.state == .aboveThreshold)
        #expect(rings[work.id]?.percentText == "75")
        #expect(rings[deskID]?.state == .belowThreshold)
    }

    @Test("rule count includes every rule targeting the context, enabled or not")
    func ringRuleCount() throws {
        let disabled = Rule(
            type: KeyedSource.ruleType, objects: [["key": "x"]], contextID: work.id, confidence: 0.9, enabled: false)
        // Refers to Work through its objects but targets Home: not counted for Work.
        let contextRule = Rule(type: .contextActive, objects: [["context": work.id.uuidString]], contextID: home.id)
        let (_, model) = try makeModel(rules: [keyed("a", work.id), keyed("b", work.id), disabled, contextRule])
        let rings = entries(model)
        #expect(rings[work.id]?.ruleCount == 3)
        #expect(rings[home.id]?.ruleCount == 1)
        #expect(rings[officeID]?.ruleCount == 0)
    }

    @Test("status texts per state, with rule counts in singular and plural")
    func ringStatusTexts() async throws {
        let (harness, model) = try makeEvaluatingModel(
            rules: [
                keyed("h", home.id, confidence: 0.95), keyed("w", work.id, confidence: 0.8),
                keyed("w2", work.id, confidence: 0.1), keyed("d", deskID, confidence: 0.1),
            ],
            threshold: 0.9)
        harness.source.matchingKeys = ["h", "w"]
        await harness.coordinator.tick()

        var rings = entries(model)
        #expect(rings[home.id]?.statusText == "Active now · auto")
        #expect(rings[work.id]?.statusText == "2 rules · below threshold")
        #expect(rings[deskID]?.statusText == "1 rule · below threshold")
        #expect(rings[officeID]?.statusText == "0 rules · below threshold")

        harness.coordinator.forceContext(deskID)
        rings = entries(model)
        #expect(rings[deskID]?.statusText == "Active now · forced")
        #expect(rings[work.id]?.statusText == "2 rules · active (parent)")
        #expect(rings[officeID]?.statusText == "0 rules · active (parent)")
    }

    @Test("above-threshold status text")
    func ringStatusAbove() async throws {
        let (harness, model) = try makeEvaluatingModel(
            rules: [keyed("h", home.id, confidence: 0.95), keyed("w", work.id, confidence: 0.8)], threshold: 0.75)
        harness.source.matchingKeys = ["h", "w"]
        await harness.coordinator.tick()
        #expect(entries(model)[work.id]?.statusText == "1 rule · above threshold")
    }

    @Test("accessibility labels name the context, the percent and the state")
    func ringAccessibilityLabels() async throws {
        let (harness, model) = try makeEvaluatingModel(
            rules: [keyed("h", home.id, confidence: 0.97), keyed("w", work.id, confidence: 0.8)], threshold: 0.9)
        harness.source.matchingKeys = ["h", "w"]
        await harness.coordinator.tick()

        var rings = entries(model)
        #expect(rings[home.id]?.accessibilityLabel == "Home, confidence 97 percent, active")
        #expect(rings[work.id]?.accessibilityLabel == "Work, confidence 80 percent, below threshold")

        harness.coordinator.forceContext(officeID)
        rings = entries(model)
        // The bare name, not the "Work › Office" path.
        #expect(rings[officeID]?.accessibilityLabel.hasPrefix("Office, confidence ") == true)
        #expect(rings[officeID]?.accessibilityLabel.hasSuffix(" percent, forced") == true)
        #expect(rings[work.id]?.accessibilityLabel.hasSuffix(" percent, active parent") == true)
    }

    @Test("the accessibility label names the above-threshold state")
    func ringAccessibilityLabelAbove() async throws {
        let (harness, model) = try makeEvaluatingModel(
            rules: [keyed("h", home.id, confidence: 0.97), keyed("w", work.id, confidence: 0.8)], threshold: 0.75)
        harness.source.matchingKeys = ["h", "w"]
        await harness.coordinator.tick()
        #expect(entries(model)[work.id]?.accessibilityLabel == "Work, confidence 80 percent, above threshold")
    }

    @Test("the help text gives the ancestor path and the status, so equal names stay apart")
    func ringHelpText() throws {
        let (harness, model) = try makeModel()
        harness.coordinator.forceContext(officeID)
        let rings = entries(model)
        #expect(rings[officeID]?.helpText == "Work › Office · Active now · forced")
        #expect(rings[deskID]?.helpText == "Work › Office › Desk · 0 rules · below threshold")
        #expect(rings[home.id]?.helpText == "Home · 0 rules · below threshold")
    }

    // MARK: Rings: empty states

    @Test("no contexts means no ring entries")
    func ringEntriesEmptyTree() throws {
        let (_, model) = try makeModel(contexts: [])
        let ring = model.ringEntries(limit: 6)
        #expect(ring.visible.isEmpty)
        #expect(ring.overflow.isEmpty)
    }

    @Test("without rules or evaluation every ring reads 0 % and below threshold")
    func ringEntriesNoRules() throws {
        let (_, model) = try makeModel()
        let rings = model.ringEntries(limit: 6).visible
        #expect(rings.count == 4)
        #expect(rings.allSatisfy { $0.confidence == 0 && $0.percentText == "0" })
        #expect(rings.allSatisfy { $0.ruleCount == 0 && $0.state == .belowThreshold })
        #expect(rings.allSatisfy { $0.statusText == "0 rules · below threshold" })
        #expect(rings.first?.accessibilityLabel == "Home, confidence 0 percent, below threshold")
    }

    @Test("several active contexts are each active, and each of their ancestors an active parent")
    func ringEntriesMultipleActive() async throws {
        let (harness, model) = try makeEvaluatingModel(
            rules: [keyed("h", home.id, confidence: 0.95), keyed("d", deskID, confidence: 0.95)],
            threshold: 0.9, multiple: true)
        harness.source.matchingKeys = ["h", "d"]
        await harness.coordinator.tick()

        let rings = entries(model)
        #expect(rings[home.id]?.state == .active)
        #expect(rings[deskID]?.state == .active)
        #expect(rings[home.id]?.statusText == "Active now · auto")
        #expect(rings[deskID]?.statusText == "Active now · auto")
        #expect(rings[work.id]?.state == .activeParent)
        #expect(rings[officeID]?.state == .activeParent)
    }

    // MARK: Active summary

    @Test("no active context reads 'No context', like the menu-bar title")
    func activeSummaryNone() throws {
        let (_, model) = try makeModel()
        #expect(model.activeSummary == "No context")
    }

    @Test("an empty tree reads 'No context'")
    func activeSummaryEmptyTree() throws {
        let (_, model) = try makeModel(contexts: [])
        #expect(model.activeSummary == "No context")
    }

    @Test("one context activated by evaluation reads '<name> · auto'")
    func activeSummaryAuto() async throws {
        let (harness, model) = try makeEvaluatingModel(rules: [keyed("o", officeID, confidence: 0.95)], threshold: 0.9)
        harness.source.matchingKeys = ["o"]
        await harness.coordinator.tick()
        try #require(harness.coordinator.activeContextIDs == [officeID])
        #expect(model.activeSummary == "Office · auto", "bare name, not the 'Work › Office' title")
    }

    @Test("one forced context reads '<name> · forced'")
    func activeSummaryForced() throws {
        let (harness, model) = try makeModel()
        harness.coordinator.forceContext(officeID)
        #expect(model.activeSummary == "Office · forced")
    }

    @Test("several active contexts are listed in pre-order, comma-separated")
    func activeSummaryMultiple() async throws {
        // Stored order puts Desk before Home; the summary follows the outline (Home, then Work › Office › Desk).
        let (harness, model) = try makeEvaluatingModel(
            contexts: [desk, home, office, work],
            rules: [keyed("h", home.id, confidence: 0.95), keyed("d", deskID, confidence: 0.95)],
            threshold: 0.9, multiple: true)
        harness.source.matchingKeys = ["h", "d"]
        await harness.coordinator.tick()
        try #require(harness.coordinator.activeContextIDs == [home.id, deskID])
        #expect(model.activeSummary == "Home, Desk · auto")
    }

    // MARK: Reparent

    @Test("moving a context into itself or its subtree is rejected")
    func reparentRejectsCycles() throws {
        let (harness, model) = try makeModel()
        #expect(model.canMove(work.id, to: work.id) == false)
        #expect(model.canMove(work.id, to: officeID) == false)
        #expect(model.canMove(work.id, to: deskID) == false)
        #expect(model.move(work.id, to: deskID) == false)
        #expect(harness.coordinator.tree.context(work.id)?.parentID == nil)
    }

    @Test("moving to the current parent or to unknown contexts is not a valid drop")
    func reparentRejectsNoOpsAndUnknown() throws {
        let (_, model) = try makeModel()
        #expect(model.canMove(officeID, to: work.id) == false)
        #expect(model.canMove(home.id, to: nil) == false)
        #expect(model.canMove(home.id, to: UUID()) == false)
        #expect(model.canMove(UUID(), to: home.id) == false)
    }

    @Test("valid moves reparent and persist")
    func reparentValid() throws {
        let (harness, model) = try makeModel()
        #expect(model.canMove(officeID, to: home.id))
        #expect(model.move(officeID, to: home.id))
        #expect(model.rows.map(\.name) == ["Home", "Office", "Desk", "Work"])
        #expect(model.rows.map(\.depth) == [0, 1, 2, 0])
        #expect(harness.store.load().configuration.contexts.first { $0.id == officeID }?.parentID == home.id)

        // Back to the top level.
        #expect(model.canMove(deskID, to: nil))
        #expect(model.move(deskID, to: nil))
        #expect(harness.coordinator.tree.context(deskID)?.parentID == nil)
    }

    // MARK: Remove

    @Test("remove confirmation lists all descendants and counts rules and actions removed")
    func removalSummary() throws {
        let contextRule = Rule(type: .contextActive, objects: [["context": deskID.uuidString]], contextID: home.id)
        let (_, model) = try makeModel(
            rules: [keyed("a", work.id), keyed("b", officeID), keyed("c", home.id), contextRule],
            actions: [action(work.id), action(deskID), action(home.id)]
        )
        let summary = try #require(model.removalSummary(for: work.id))
        #expect(summary.name == "Work")
        #expect(summary.descendantNames == ["Office", "Desk"])
        // Rules on Work/Office plus the Home rule that refers to Desk being active.
        #expect(summary.ruleCount == 3)
        #expect(summary.actionCount == 2)
        #expect(summary.title == "Remove “Work”?")
        #expect(summary.message == "“Work” and its 2 child contexts (Office, Desk) will be removed, "
            + "together with 3 rules and 2 actions. This cannot be undone.")
    }

    @Test("remove confirmation counts only rules that end up without objects, like the removal")
    func removalSummaryCountsPerObject() throws {
        let deskObject = ["context": deskID.uuidString]
        let officeObject = ["context": officeID.uuidString]
        let homeObject = ["context": home.id.uuidString]
        let rules = [
            // Loses Desk but keeps Home → trimmed, not counted.
            Rule(type: .contextActive, objects: [deskObject, homeObject], contextID: home.id),
            // Every object is removed → counted.
            Rule(type: .contextActive, objects: [deskObject, officeObject], contextID: home.id),
            // Already empty → untouched, not counted.
            Rule(type: .contextActive, objects: [], contextID: home.id),
            keyed("a", officeID),
        ]
        let (harness, model) = try makeModel(rules: rules)
        let summary = try #require(model.removalSummary(for: officeID))
        #expect(summary.ruleCount == 2)
        // The first rule survives with fewer objects; the confirmation can mention it.
        #expect(summary.trimmedRuleCount == 1)
        #expect(summary.message == "“Office” and its 1 child context (Desk) will be removed, together with 2 rules and "
            + "0 actions. 1 rule will lose entries that refer to these contexts. This cannot be undone.")

        let before = harness.coordinator.rules.count
        model.remove(officeID)
        #expect(before - harness.coordinator.rules.count == summary.ruleCount)
        #expect(harness.coordinator.rules.first?.objects == [homeObject])
    }

    @Test("remove confirmation mentions trimmed rules even when nothing else is removed")
    func removalSummaryOnlyTrimmed() throws {
        let deskObject = ["context": deskID.uuidString]
        let homeObject = ["context": home.id.uuidString]
        let rules = [
            Rule(type: .contextActive, objects: [deskObject, homeObject], contextID: home.id),
            Rule(type: .contextActive, objects: [homeObject, deskObject], contextID: work.id),
        ]
        let (_, model) = try makeModel(rules: rules)
        let summary = try #require(model.removalSummary(for: deskID))
        #expect(summary.ruleCount == 0)
        #expect(summary.trimmedRuleCount == 2)
        #expect(summary.message == "“Desk” will be removed. No rules or actions are removed. "
            + "2 rules will lose entries that refer to this context. This cannot be undone.")
    }

    @Test("remove confirmation for a leaf without rules or actions")
    func removalSummaryLeaf() throws {
        let (_, model) = try makeModel(actions: [action(work.id)])
        let summary = try #require(model.removalSummary(for: deskID))
        #expect(summary.descendantNames.isEmpty)
        #expect(summary.ruleCount == 0)
        #expect(summary.trimmedRuleCount == 0)
        #expect(summary.actionCount == 0)
        #expect(summary.message == "“Desk” will be removed. No rules or actions are affected. This cannot be undone.")
    }

    @Test("remove confirmation uses singular wording")
    func removalSummarySingular() throws {
        let (_, model) = try makeModel(rules: [keyed("a", officeID)], actions: [action(deskID)])
        let summary = try #require(model.removalSummary(for: officeID))
        #expect(summary.message == "“Office” and its 1 child context (Desk) will be removed, "
            + "together with 1 rule and 1 action. This cannot be undone.")
    }

    @Test("no removal summary for unknown contexts")
    func removalSummaryUnknown() throws {
        let (_, model) = try makeModel()
        #expect(model.removalSummary(for: UUID()) == nil)
    }

    @Test("confirmed removal deletes the subtree, its rules and actions, and clears the selection")
    func remove() throws {
        let (harness, model) = try makeModel(rules: [keyed("a", officeID)], actions: [action(deskID), action(home.id)])
        model.selectedID = officeID
        model.remove(officeID)
        #expect(model.rows.map(\.name) == ["Home", "Work"])
        #expect(harness.coordinator.rules.isEmpty)
        #expect(harness.coordinator.actions.map(\.contextID) == [home.id])
        #expect(model.selectedID == nil)
    }

    // MARK: Editor

    @Test("a new draft has an empty name, the given parent and a default color")
    func newDraft() throws {
        let (_, model) = try makeModel()
        let draft = model.newDraft(parentID: work.id)
        #expect(draft.isNew)
        #expect(draft.name.isEmpty)
        #expect(draft.parentID == work.id)
        #expect(draft.iconColor == .blue)
        #expect(draft.isValid == false)
    }

    @Test("a new draft ignores an unknown parent")
    func newDraftUnknownParent() throws {
        let (_, model) = try makeModel()
        #expect(model.newDraft(parentID: UUID()).parentID == nil)
    }

    @Test("names must not be blank", arguments: [("", false), ("   ", false), ("\n", false), ("Café", true), (" Lab ", true)])
    func nameValidation(name: String, valid: Bool) {
        var draft = ContextDraft(name: name)
        #expect(draft.isValid == valid)
        draft.name = name
        #expect(draft.trimmedName == name.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    @Test("saving a new draft adds the context with trimmed name and selects it")
    func saveNew() throws {
        let (harness, model) = try makeModel()
        var draft = model.newDraft(parentID: home.id)
        draft.name = "  Garden "
        draft.iconColor = .orange
        #expect(model.save(draft))
        let added = try #require(harness.coordinator.tree.contexts.last)
        #expect(added.name == "Garden")
        #expect(added.parentID == home.id)
        #expect(added.iconColor == .orange)
        #expect(model.selectedID == added.id)
        #expect(model.rows.map(\.name) == ["Home", "Garden", "Work", "Office", "Desk"])
    }

    @Test("saving an invalid draft changes nothing")
    func saveInvalid() throws {
        let (harness, model) = try makeModel()
        #expect(model.save(model.newDraft(parentID: nil)) == false)
        #expect(harness.coordinator.tree.contexts.count == 4)
    }

    @Test("editing updates name, color and parent")
    func saveExisting() throws {
        let (harness, model) = try makeModel()
        var draft = try #require(model.draft(for: officeID))
        #expect(draft.isNew == false)
        #expect(draft.name == "Office")
        #expect(draft.parentID == work.id)
        #expect(draft.iconColor == .pink)
        draft.name = "HQ"
        draft.iconColor = .red
        draft.parentID = home.id
        #expect(model.save(draft))
        let saved = try #require(harness.coordinator.tree.context(officeID))
        #expect(saved.name == "HQ")
        #expect(saved.iconColor == .red)
        #expect(saved.parentID == home.id)
        #expect(model.errorMessage == nil)
    }

    @Test("editing into the own subtree fails with an error message")
    func saveCycle() throws {
        let (harness, model) = try makeModel()
        var draft = try #require(model.draft(for: work.id))
        draft.parentID = deskID
        #expect(model.save(draft) == false)
        #expect(harness.coordinator.tree.context(work.id)?.parentID == nil)
        #expect(model.errorMessage != nil)
    }

    @Test("parent options exclude the edited context and its subtree")
    func parentOptions() throws {
        let (_, model) = try makeModel()
        let editing = try #require(model.draft(for: work.id))
        #expect(model.parentOptions(for: editing).map(\.id) == [home.id])
        let new = model.newDraft(parentID: nil)
        #expect(model.parentOptions(for: new).map(\.title) == ["Home", "Work", "Work › Office", "Work › Office › Desk"])
    }

    @Test("color options are ControlApp tokens and include a draft's current color")
    func colorOptions() throws {
        let (_, model) = try makeModel()
        #expect(ContextOutlineModel.iconColorOptions.contains(.blue))
        // Tokens that vanish on white or on the dark-blue sidebar are not offered.
        for hidden: CAColorToken in [.white, .ghostGray, .paleBlue, .darkBlue, .mutedBlue] {
            #expect(ContextOutlineModel.iconColorOptions.contains(hidden) == false)
        }
        var draft = model.newDraft(parentID: nil)
        draft.iconColor = .ghostGray
        #expect(model.colorOptions(for: draft).last == .ghostGray)
        draft.iconColor = .pink
        #expect(model.colorOptions(for: draft) == ContextOutlineModel.iconColorOptions)
    }
}
