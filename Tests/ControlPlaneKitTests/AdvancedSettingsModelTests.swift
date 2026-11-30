import Foundation
import Testing
@testable import ControlPlaneKit

/// 2027-01-15 08:00:00 UTC.
private let logStart = Date(timeIntervalSince1970: 1_800_000_000)

/// Settable clock shared with the coordinator's `now` closure.
private final class TestClock: @unchecked Sendable {
    var now = logStart
}

/// A coordinator with a fixed clock and a temp config dir.
@MainActor
private final class AdvancedHarness {

    let directory: URL
    let coordinator: ControlPlaneCoordinator
    let clock = TestClock()

    init(contexts: [ContextItem]) throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AdvancedSettingsModelTests-\(UUID().uuidString)", isDirectory: true)
        let store = ConfigStore(directory: directory)
        try store.save(Configuration(contexts: contexts, rules: [], actions: [], settings: Settings()))
        let clock = clock
        coordinator = ControlPlaneCoordinator(
            store: store,
            registry: SourceRegistry(sources: []),
            performer: ActionPerformer(),
            scheduler: ManualScheduler(),
            timer: FakeTimer(),
            triggers: FakeTriggers(),
            now: { clock.now }
        )
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }
}

@Suite("AdvancedSettingsModel")
@MainActor
struct AdvancedSettingsModelTests {
    let home = ContextItem(name: "Home", iconColor: .blue)
    let work = ContextItem(name: "Work", iconColor: .purple)

    private func makeModel() throws -> (AdvancedHarness, AdvancedSettingsModel) {
        let harness = try AdvancedHarness(contexts: [home, work])
        let model = AdvancedSettingsModel(coordinator: harness.coordinator,
                                          timeZone: TimeZone(identifier: "UTC")!)
        return (harness, model)
    }

    // MARK: Settings

    @Test("multiple active contexts reads and persists the setting")
    func multipleActiveContexts() throws {
        let (harness, model) = try makeModel()
        #expect(model.allowMultipleActiveContexts == false)
        model.allowMultipleActiveContexts = true
        #expect(harness.coordinator.settings.allowMultipleActiveContexts)
        let saved = ConfigStore(directory: harness.directory).load().configuration.settings
        #expect(saved.allowMultipleActiveContexts)
    }

    @Test("the configuration folder is the store's directory")
    func configurationFolder() throws {
        let (harness, model) = try makeModel()
        #expect(model.configurationDirectory == harness.directory)
    }

    // MARK: Log

    @Test("log rows are newest first with time, level and message")
    func logRowsNewestFirst() throws {
        let (harness, model) = try makeModel()
        harness.coordinator.forceContext(home.id)
        harness.clock.now = logStart.addingTimeInterval(65)
        harness.coordinator.forceContext(UUID())

        let rows = model.logRows
        #expect(rows.count == 2)
        #expect(rows[0].level == .warning)
        #expect(rows[0].message.hasPrefix("Cannot force unknown context"))
        #expect(rows[0].timeText == "08:01:05")
        #expect(rows[1].level == .info)
        #expect(rows[1].message == "Forced Home")
        #expect(rows[1].timeText == "08:00:00")
    }

    @Test("each level maps to a colour token and a title")
    func levelStyling() {
        #expect(AdvancedSettingsModel.color(for: .info) == .blue)
        #expect(AdvancedSettingsModel.color(for: .warning) == .orange)
        #expect(AdvancedSettingsModel.color(for: .error) == .red)
        #expect(AdvancedSettingsModel.title(for: .info) == "Info")
        #expect(AdvancedSettingsModel.title(for: .warning) == "Warning")
        #expect(AdvancedSettingsModel.title(for: .error) == "Error")
    }

    @Test("pausing freezes the visible log and counts the hidden new entries")
    func pauseFreezesLog() throws {
        let (harness, model) = try makeModel()
        harness.coordinator.forceContext(home.id)
        model.isPaused = true
        harness.coordinator.forceContext(work.id)
        harness.coordinator.forceContext(home.id)

        #expect(model.logRows.map(\.message) == ["Forced Home"])
        #expect(model.hiddenEntryCount == 2)

        model.isPaused = false
        #expect(model.logRows.map(\.message) == ["Forced Home", "Forced Work", "Forced Home"])
        #expect(model.hiddenEntryCount == 0)
    }

    @Test("clear empties the coordinator's log, also while paused")
    func clearLog() throws {
        let (harness, model) = try makeModel()
        harness.coordinator.forceContext(home.id)
        model.isPaused = true
        harness.coordinator.forceContext(work.id)
        model.clearLog()

        #expect(harness.coordinator.eventLog.entries.isEmpty)
        #expect(model.logRows.isEmpty)
        #expect(model.hiddenEntryCount == 0)

        harness.coordinator.forceContext(home.id)
        #expect(model.logRows.isEmpty) // still paused
        #expect(model.hiddenEntryCount == 1)
        model.isPaused = false
        #expect(model.logRows.map(\.message) == ["Forced Home"])
    }

    @Test("the summary tells how many entries are shown")
    func summary() throws {
        let (harness, model) = try makeModel()
        #expect(model.logSummary == "No events")
        harness.coordinator.forceContext(home.id)
        #expect(model.logSummary == "1 event")
        harness.coordinator.forceContext(work.id)
        #expect(model.logSummary == "2 events")
    }
}
