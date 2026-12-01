import Foundation
import Testing
@testable import ControlAppKit

@Suite("MenuBarModel")
@MainActor
struct MenuBarModelTests {
    let home = ContextItem(name: "Home", iconColor: .blue)
    let work = ContextItem(name: "Work", iconColor: .purple)
    let office: ContextItem
    let desk: ContextItem

    init() {
        office = ContextItem(parentID: work.id, name: "Office", iconColor: .pink)
        desk = ContextItem(parentID: office.id, name: "Desk", iconColor: .orange)
    }

    private func makeModel(_ configure: (inout Settings) -> Void = { _ in }) throws
        -> (CoordinatorHarness, MenuBarModel) {
        var settings = Settings()
        settings.enabledSources = ["keyed", .contextEvidence]
        configure(&settings)
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home, work, office, desk], rules: [], actions: [], settings: settings))
        return (harness, MenuBarModel(coordinator: harness.coordinator))
    }

    // MARK: Label

    @Test("title follows the menu bar display setting")
    func titlePerDisplay() throws {
        let (harness, model) = try makeModel()
        harness.coordinator.forceContext(office.id)

        var settings = harness.coordinator.settings
        settings.menuBarDisplay = .iconAndName
        harness.coordinator.updateSettings(settings)
        #expect(model.showsIcon)
        #expect(model.title == "Office")

        settings.menuBarDisplay = .nameOnly
        harness.coordinator.updateSettings(settings)
        #expect(!model.showsIcon)
        #expect(model.title == "Office")

        settings.menuBarDisplay = .iconOnly
        harness.coordinator.updateSettings(settings)
        #expect(model.showsIcon)
        #expect(model.title == nil)
    }

    @Test("title lists multiple active contexts in tree order; empty set reads 'No context'")
    func titleMultipleAndEmpty() async throws {
        let (harness, model) = try makeModel { $0.menuBarDisplay = .nameOnly }
        #expect(model.title == "No context")
        #expect(model.iconColor == nil)

        // Multiple active contexts via a launch restore.
        var settings = harness.coordinator.settings
        settings.persistentContextIDs = [desk.id, home.id]
        settings.allowMultipleActiveContexts = true
        try ConfigStore(directory: harness.directory).save(Configuration(
            contexts: [home, work, office, desk], rules: [], actions: [], settings: settings))
        harness.makeCoordinator()
        let restored = MenuBarModel(coordinator: harness.coordinator)
        await harness.coordinator.start()
        #expect(restored.title == "Home, Desk")
        #expect(restored.iconColor == .blue)
        #expect(restored.headerLines == ["Active: Home", "Active: Work › Office › Desk"])
        harness.coordinator.stop()
    }

    @Test("the icon takes the colour of the active context")
    func iconColor() throws {
        let (harness, model) = try makeModel()
        #expect(model.iconColor == nil)
        harness.coordinator.forceContext(office.id)
        #expect(model.iconColor == .pink)
        harness.coordinator.forceContext(home.id)
        #expect(model.iconColor == .blue)
    }

    // MARK: Header

    @Test("header shows the active contexts with their tree path")
    func header() throws {
        let (harness, model) = try makeModel()
        #expect(model.headerLines == ["No active context"])
        harness.coordinator.forceContext(desk.id)
        #expect(model.headerLines == ["Active: Work › Office › Desk (forced)"])
    }

    // MARK: Force context

    @Test("force-context entries follow the tree with indent by depth and mark the forced one")
    func forceEntries() throws {
        let (harness, model) = try makeModel()
        harness.coordinator.forceContext(office.id)
        let entries = model.forceEntries
        #expect(entries.map(\.id) == [home.id, work.id, office.id, desk.id])
        #expect(entries.map(\.depth) == [0, 0, 1, 2])
        #expect(entries.map(\.title) == ["Home", "Work", "    Office", "        Desk"])
        #expect(entries.map(\.isForced) == [false, false, true, false])
        #expect(entries.map(\.isActive) == [false, false, true, false])
    }

    @Test("choosing an entry forces that context")
    func forceFromMenu() throws {
        let (harness, model) = try makeModel()
        model.force(work.id)
        #expect(harness.coordinator.activeContextIDs == [work.id])
        #expect(harness.coordinator.forcedContextIDs == [work.id])
        #expect(model.forceEntries.first(where: { $0.id == work.id })?.isForced == true)
    }

    // MARK: Rings

    @Test("ring entries come from the context outline, in pre-order, with state and labels")
    func ringEntries() throws {
        let (harness, model) = try makeModel()
        harness.coordinator.forceContext(office.id)
        let entries = model.ringEntries
        #expect(entries.map(\.id) == [home.id, work.id, office.id, desk.id])
        #expect(entries.map(\.state) == [.belowThreshold, .activeParent, .forced, .belowThreshold])
        #expect(entries[2].accessibilityLabel.hasPrefix("Office, confidence"))
        #expect(entries == ContextOutlineModel(coordinator: harness.coordinator).ringEntries(limit: 6).visible)
        #expect(model.overflowEntries.isEmpty)
    }

    @Test("more than six contexts: six rings, the rest as overflow entries in the same order")
    func ringOverflow() throws {
        let extra = (1...4).map { ContextItem(name: "Extra \($0)", iconColor: .blue) }
        var settings = Settings()
        settings.enabledSources = ["keyed", .contextEvidence]
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [home, work, office, desk] + extra, rules: [], actions: [], settings: settings))
        let model = MenuBarModel(coordinator: harness.coordinator)
        let all = model.forceEntries.map(\.id)
        #expect(all.count == 8)
        #expect(model.ringEntries.map(\.id) == Array(all.prefix(6)))
        #expect(model.overflowEntries.map(\.id) == Array(all.dropFirst(6)))
        #expect(model.overflowEntries.map(\.name) == ["Extra 3", "Extra 4"])
    }

    @Test("tapping a ring forces its context; tapping the forced ring again keeps it forced")
    func ringTapForces() throws {
        let (harness, model) = try makeModel()
        let tapped = try #require(model.ringEntries.first { $0.id == work.id })
        model.force(tapped.id)
        #expect(harness.coordinator.forcedContextIDs == [work.id])
        #expect(model.ringEntries.first { $0.id == work.id }?.state == .forced)

        model.force(tapped.id)
        #expect(harness.coordinator.forcedContextIDs == [work.id])
        #expect(harness.coordinator.activeContextIDs == [work.id])
    }

    @Test("Auto pill reflects and toggles automatic switching")
    func autoPill() throws {
        let (harness, model) = try makeModel()
        #expect(model.autoTitle == "Auto")
        #expect(model.isSwitchingEnabled)
        model.toggleSwitching()
        #expect(model.isSwitchingEnabled == false)
        #expect(harness.coordinator.settings.enableSwitching == false)
    }

    @Test("panel strings")
    func panelStrings() throws {
        let (_, model) = try makeModel()
        #expect(model.contextsHeaderTitle == "CONTEXTS")
        #expect(model.moreContextsTitle == "More contexts…")
        #expect(model.hintText == "Tap a ring to force that context.")
    }

    // MARK: Sticky

    @Test("sticky toggle drives the coordinator; its label notes when switching is held")
    func stickyLabel() throws {
        let (harness, model) = try makeModel()
        #expect(model.stickyTitle == "Stick forced contexts")
        #expect(model.stickyCaption == nil)

        model.stickForcedContexts = true
        #expect(harness.coordinator.stickForcedContexts)
        // Nothing forced yet: sticky has no effect.
        #expect(model.stickyCaption == nil)

        model.force(office.id)
        #expect(model.stickyCaption == "Holding Office")

        model.stickForcedContexts = false
        #expect(!harness.coordinator.stickForcedContexts)
        #expect(model.stickyCaption == nil)
    }

    // MARK: Switching

    @Test("switching toggle flips and persists the setting")
    func switchingToggle() throws {
        let (harness, model) = try makeModel()
        #expect(model.isSwitchingEnabled)
        #expect(model.switchingToggleTitle == "Disable automatic switching")
        model.toggleSwitching()
        #expect(!harness.coordinator.settings.enableSwitching)
        #expect(model.switchingToggleTitle == "Enable automatic switching")
        #expect(model.headerLines.last == "Automatic switching is off")
        let saved = ConfigStore(directory: harness.directory).load().configuration.settings
        #expect(!saved.enableSwitching)
        model.toggleSwitching()
        #expect(harness.coordinator.settings.enableSwitching)
    }

    // MARK: Updates

    @Test("'Check for Updates…' is enabled only while the updater can check")
    func checkForUpdatesEnablement() throws {
        let (harness, _) = try makeModel()
        let controller = FakeUpdateController(canCheck: false)
        let updates = UpdatesSettingsModel(controller: controller)
        let model = MenuBarModel(coordinator: harness.coordinator, updates: updates)
        #expect(model.checkForUpdatesTitle == "Check for Updates…")
        #expect(!model.canCheckForUpdates)
        model.checkForUpdates()
        #expect(controller.checkCount == 0)

        controller.simulateChange { $0.canCheckForUpdates = true }
        #expect(model.canCheckForUpdates)
        model.checkForUpdates()
        #expect(controller.checkCount == 1)

        // A check in progress disables the item again.
        controller.simulateChange { $0.canCheckForUpdates = false }
        #expect(!model.canCheckForUpdates)
    }

    @Test("the item names the update found in the background and brings its alert forward")
    func updateAvailableTitle() throws {
        let (harness, _) = try makeModel()
        let controller = FakeUpdateController(canCheck: true)
        let model = MenuBarModel(
            coordinator: harness.coordinator, updates: UpdatesSettingsModel(controller: controller))
        #expect(model.checkForUpdatesTitle == "Check for Updates…")

        controller.simulateChange { $0.pendingUpdateVersion = "1.0.1" }
        #expect(model.checkForUpdatesTitle == "Update Available (1.0.1)…")
        #expect(model.canCheckForUpdates)
        model.checkForUpdates()
        #expect(controller.checkCount == 1)

        // The user looked at the alert or the session ended.
        controller.simulateChange { $0.pendingUpdateVersion = nil }
        #expect(model.checkForUpdatesTitle == "Check for Updates…")
    }

    @Test("without an updater the item is disabled")
    func checkForUpdatesWithoutUpdater() throws {
        let (_, model) = try makeModel()
        #expect(model.checkForUpdatesTitle == "Check for Updates…")
        #expect(!model.canCheckForUpdates)
        model.checkForUpdates()
    }

    @Test("evaluate now runs a tick")
    func evaluateNow() async throws {
        let (harness, model) = try makeModel()
        try harness.coordinator.addRule(
            Rule(type: KeyedSource.ruleType, objects: [["key": "k"]], contextID: work.id, confidence: 0.9))
        var settings = harness.coordinator.settings
        settings.switchSmoothing = false
        harness.coordinator.updateSettings(settings)
        harness.source.matchingKeys = ["k"]
        await model.evaluateNow()
        #expect(harness.source.refreshCount == 1)
        #expect(harness.coordinator.activeContextIDs == [work.id])
    }
}
