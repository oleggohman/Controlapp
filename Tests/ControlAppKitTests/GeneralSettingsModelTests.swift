import Foundation
import Testing
@testable import ControlAppKit

/// In-memory login item registration; throws `failure` from `setEnabled` when set.
@MainActor
final class FakeLoginItemService: LoginItemService {
    var isEnabled = false
    var failure: (any Error)?
    private(set) var calls: [Bool] = []

    func setEnabled(_ enabled: Bool) throws {
        calls.append(enabled)
        if let failure { throw failure }
        isEnabled = enabled
    }
}

private struct LoginItemFailure: LocalizedError {
    var errorDescription: String? { "Operation not permitted" }
}

@Suite("GeneralSettingsModel")
@MainActor
struct GeneralSettingsModelTests {
    let home = ContextItem(name: "Home")
    let work = ContextItem(name: "Work")

    private func makeModel(
        contexts: [ContextItem] = [], settings: Settings = Settings(),
        intervalCommitDelay: Duration = .seconds(60)
    ) throws -> (CoordinatorHarness, GeneralSettingsModel, FakeLoginItemService) {
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: contexts, rules: [], actions: [], settings: settings))
        let loginItems = FakeLoginItemService()
        let model = GeneralSettingsModel(
            coordinator: harness.coordinator, loginItems: loginItems, intervalCommitDelay: intervalCommitDelay)
        return (harness, model, loginItems)
    }

    // MARK: Threshold

    @Test("threshold is clamped to 0.5...1.0", arguments: [
        (0.2, 0.5), (0.5, 0.5), (0.8, 0.8), (1.0, 1.0), (1.4, 1.0), (Double.nan, 0.5), (-Double.infinity, 0.5),
    ])
    func thresholdClamp(input: Double, expected: Double) throws {
        let (harness, model, _) = try makeModel()
        model.minimumConfidence = input
        #expect(model.minimumConfidence == expected)
        #expect(harness.coordinator.settings.minimumConfidence == expected)
    }

    @Test("an out-of-range stored threshold is shown clamped")
    func storedThresholdClamped() throws {
        var settings = Settings()
        settings.minimumConfidence = 0.1
        let (_, model, _) = try makeModel(settings: settings)
        #expect(model.minimumConfidence == 0.5)
    }

    // MARK: Interval

    @Test("update interval is clamped to 1...300 s", arguments: [
        (0.0, 1.0), (-5.0, 1.0), (1.0, 1.0), (45.0, 45.0), (300.0, 300.0), (301.0, 300.0), (Double.nan, 1.0),
    ])
    func intervalClamp(input: Double, expected: Double) throws {
        let (harness, model, _) = try makeModel()
        model.updateInterval = input
        #expect(model.updateInterval == expected)
        #expect(harness.coordinator.settings.updateInterval == expected)
    }

    @Test("changing the interval restarts the running timer with the new value")
    func intervalRestartsTimer() async throws {
        let (harness, model, _) = try makeModel()
        await harness.coordinator.start()
        model.updateInterval = 30
        #expect(harness.timer.interval == 30)
        harness.coordinator.stop()
    }

    @Test("a staged interval is shown at once but not saved while changes keep coming")
    func stagedIntervalIsNotSavedAtOnce() throws {
        let (harness, model, _) = try makeModel()
        // What a held stepper does: one change per auto-repeat step.
        for value in stride(from: 11.0, through: 27.0, by: 1) {
            model.stageUpdateInterval(value)
        }
        #expect(model.displayedUpdateInterval == 27)
        #expect(harness.coordinator.settings.updateInterval == 10)
        #expect(harness.store.load().configuration.settings.updateInterval == 10)

        model.commitStagedUpdateInterval()
        #expect(model.displayedUpdateInterval == 27)
        #expect(harness.coordinator.settings.updateInterval == 27)
        #expect(harness.store.load().configuration.settings.updateInterval == 27)
    }

    @Test("a staged interval is saved once the changes stop")
    func stagedIntervalIsSavedWhenIdle() async throws {
        let (harness, model, _) = try makeModel(intervalCommitDelay: .milliseconds(30))
        await harness.coordinator.start()
        model.stageUpdateInterval(20)
        model.stageUpdateInterval(21)
        model.stageUpdateInterval(22)
        #expect(harness.timer.interval == 10)

        for _ in 0..<200 where harness.coordinator.settings.updateInterval != 22 {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(harness.coordinator.settings.updateInterval == 22)
        #expect(harness.timer.interval == 22)
        #expect(model.displayedUpdateInterval == 22)
        harness.coordinator.stop()
    }

    @Test("a staged interval is saved even when the model is released before the changes stop")
    func stagedIntervalSurvivesTheModel() async throws {
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [], rules: [], actions: [], settings: Settings()))
        var model: GeneralSettingsModel? = GeneralSettingsModel(
            coordinator: harness.coordinator, loginItems: FakeLoginItemService(),
            intervalCommitDelay: .milliseconds(30))
        model?.stageUpdateInterval(22)
        // What closing the settings window does.
        model = nil

        for _ in 0..<100 where harness.coordinator.settings.updateInterval != 22 {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(harness.coordinator.settings.updateInterval == 22)
        #expect(harness.store.load().configuration.settings.updateInterval == 22)
    }

    @Test("a staged interval committed at quit, after the coordinator stopped, is still saved")
    func stagedIntervalCommittedAfterStop() async throws {
        let (harness, model, _) = try makeModel()
        await harness.coordinator.start()
        model.stageUpdateInterval(42)
        // Quit order is not guaranteed: the app delegate may stop the coordinator first.
        harness.coordinator.stop()
        model.commitStagedUpdateInterval()
        #expect(harness.store.load().configuration.settings.updateInterval == 42)
        #expect(harness.timer.interval == nil)
    }

    @Test("the coordinator saves a staged interval when it commits pending edits at quit")
    func stagedIntervalCommittedByCoordinator() async throws {
        let (harness, model, _) = try makeModel()
        await harness.coordinator.start()
        model.stageUpdateInterval(42)
        // What the app delegate does in applicationWillTerminate; no window (and no view) is involved.
        harness.coordinator.commitPendingEdits()
        harness.coordinator.stop()
        #expect(model.displayedUpdateInterval == 42)
        #expect(harness.store.load().configuration.settings.updateInterval == 42)
    }

    @Test("the coordinator does not keep released models and skips them when committing pending edits")
    func pendingEditsRegistryHoldsModelsWeakly() throws {
        let harness = try CoordinatorHarness(configuration: Configuration(
            contexts: [], rules: [], actions: [], settings: Settings()))
        var released: GeneralSettingsModel? = GeneralSettingsModel(
            coordinator: harness.coordinator, loginItems: FakeLoginItemService(), intervalCommitDelay: .seconds(60))
        weak let weakReleased = released
        released = nil
        #expect(weakReleased == nil)

        let model = GeneralSettingsModel(
            coordinator: harness.coordinator, loginItems: FakeLoginItemService(), intervalCommitDelay: .seconds(60))
        model.stageUpdateInterval(33)
        harness.coordinator.commitPendingEdits()
        #expect(harness.store.load().configuration.settings.updateInterval == 33)
    }

    @Test("staged intervals are clamped and committing with nothing staged changes nothing")
    func stagedIntervalClamped() throws {
        let (harness, model, _) = try makeModel()
        model.commitStagedUpdateInterval()
        #expect(harness.coordinator.settings.updateInterval == 10)
        model.stageUpdateInterval(999)
        #expect(model.displayedUpdateInterval == 300)
        model.stageUpdateInterval(.nan)
        #expect(model.displayedUpdateInterval == 1)
        model.commitStagedUpdateInterval()
        #expect(harness.coordinator.settings.updateInterval == 1)
    }

    // MARK: Simple settings

    @Test("toggles write through to the coordinator and are persisted")
    func togglesPersist() throws {
        let (harness, model, _) = try makeModel()
        model.enableSwitching = false
        model.switchSmoothing = false
        model.restorePersistentContext = false
        model.notificationsEnabled = false
        model.menuBarDisplay = .iconOnly

        let settings = harness.coordinator.settings
        #expect(settings.enableSwitching == false)
        #expect(settings.switchSmoothing == false)
        #expect(settings.restorePersistentContext == false)
        #expect(settings.notificationsEnabled == false)
        #expect(settings.menuBarDisplay == .iconOnly)
        #expect(harness.store.load().configuration.settings == settings)
    }

    @Test("menu bar display options have titles in declaration order")
    func menuBarDisplayTitles() {
        #expect(MenuBarDisplay.allCases.map(GeneralSettingsModel.title(for:))
            == ["Icon only", "Name only", "Icon and name"])
    }

    // MARK: Default context

    @Test("default context options list every context in tree order with its path")
    func defaultContextOptions() throws {
        let office = ContextItem(parentID: work.id, name: "Office")
        let (_, model, _) = try makeModel(contexts: [home, work, office])
        #expect(model.defaultContextOptions.map(\.id) == [home.id, work.id, office.id])
        #expect(model.defaultContextOptions.map(\.title) == ["Home", "Work", "Work › Office"])
        #expect(model.defaultContextOptions.map(\.depth) == [0, 0, 1])
    }

    @Test("context options carry each context's icon colour")
    func contextOptionIconColor() throws {
        let tinted = ContextItem(name: "Gym", iconColor: .orange)
        let (_, model, _) = try makeModel(contexts: [tinted])
        #expect(model.defaultContextOptions.map(\.iconColor) == [.orange])
    }

    @Test("default context options are empty without contexts")
    func defaultContextOptionsEmpty() throws {
        let (_, model, _) = try makeModel()
        #expect(model.defaultContextOptions.isEmpty)
    }

    @Test("choosing a default context stores it; unknown IDs are ignored")
    func chooseDefaultContext() throws {
        let (harness, model, _) = try makeModel(contexts: [home, work])
        model.defaultContextID = work.id
        #expect(harness.coordinator.settings.defaultContextID == work.id)
        model.defaultContextID = UUID()
        #expect(harness.coordinator.settings.defaultContextID == work.id)
        model.defaultContextID = nil
        #expect(harness.coordinator.settings.defaultContextID == nil)
    }

    @Test("enabling the default context without a choice picks the first context")
    func enableDefaultPicksFirst() throws {
        let (harness, model, _) = try makeModel(contexts: [home, work])
        model.useDefaultContext = true
        #expect(harness.coordinator.settings.useDefaultContext)
        #expect(harness.coordinator.settings.defaultContextID == home.id)
    }

    @Test("enabling the default context keeps an existing choice")
    func enableDefaultKeepsChoice() throws {
        var settings = Settings()
        settings.defaultContextID = work.id
        let (harness, model, _) = try makeModel(contexts: [home, work], settings: settings)
        model.useDefaultContext = true
        #expect(harness.coordinator.settings.defaultContextID == work.id)
    }

    // MARK: Start at login

    @Test("enabling start at login registers the login item and persists the flag")
    func startAtLoginEnables() throws {
        let (harness, model, loginItems) = try makeModel()
        model.startAtLogin = true
        #expect(loginItems.calls == [true])
        #expect(loginItems.isEnabled)
        #expect(model.startAtLogin)
        #expect(harness.coordinator.settings.startAtLogin)
        #expect(model.loginItemError == nil)

        model.startAtLogin = false
        #expect(loginItems.calls == [true, false])
        #expect(harness.coordinator.settings.startAtLogin == false)
    }

    @Test("a failing login item registration keeps the old value and reports the error")
    func startAtLoginFailure() throws {
        let (harness, model, loginItems) = try makeModel()
        loginItems.failure = LoginItemFailure()
        model.startAtLogin = true
        #expect(model.startAtLogin == false)
        #expect(harness.coordinator.settings.startAtLogin == false)
        #expect(model.loginItemError == "Operation not permitted")

        // A later success clears the error.
        loginItems.failure = nil
        model.startAtLogin = true
        #expect(model.startAtLogin)
        #expect(model.loginItemError == nil)
    }

    @Test("refreshing adopts the system's login item state")
    func refreshLoginItemStatus() throws {
        var settings = Settings()
        settings.startAtLogin = true
        let (harness, model, loginItems) = try makeModel(settings: settings)
        loginItems.isEnabled = false // removed by the user in System Settings
        model.refreshLoginItemStatus()
        #expect(model.startAtLogin == false)
        #expect(harness.coordinator.settings.startAtLogin == false)
        #expect(loginItems.calls.isEmpty)
    }
}
