import Foundation
import Testing
@testable import ControlAppKit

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
    let coordinator: ControlAppCoordinator
    let clock = TestClock()

    init(contexts: [ContextItem]) throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AdvancedSettingsModelTests-\(UUID().uuidString)", isDirectory: true)
        let store = ConfigStore(directory: directory)
        try store.save(Configuration(contexts: contexts, rules: [], actions: [], settings: Settings()))
        let clock = clock
        coordinator = ControlAppCoordinator(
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

    @Test("each level maps to a title")
    func levelStyling() {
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

    // MARK: Detailed log

    @Test("detailed log is off by default and persists through the model")
    func detailedLogSetting() throws {
        let (harness, model) = try makeModel()
        #expect(model.showsDetailedLog == false)

        model.showsDetailedLog = true
        #expect(harness.coordinator.settings.detailedLog)
        #expect(ConfigStore(directory: harness.directory).load().configuration.settings.detailedLog)

        model.showsDetailedLog = false
        #expect(harness.coordinator.settings.detailedLog == false)
        #expect(ConfigStore(directory: harness.directory).load().configuration.settings.detailedLog == false)
    }

    @Test("detailed entries are hidden while the setting is off and visible while it is on")
    func detailedEntriesFilter() throws {
        let (harness, model) = try makeModel()
        harness.coordinator.log("Normal")
        harness.coordinator.logDetail("Trace")

        #expect(model.logRows.map(\.message) == ["Normal"])

        model.showsDetailedLog = true
        #expect(model.logRows.map(\.message) == ["Trace", "Normal"])
    }

    @Test("hidden counts and the summary ignore hidden detailed entries")
    func hiddenCountsIgnoreDetailedEntries() throws {
        let (harness, model) = try makeModel()
        harness.coordinator.log("Before")
        model.isPaused = true
        harness.coordinator.logDetail("Hidden trace")

        #expect(model.hiddenEntryCount == 0)
        #expect(model.logSummary == "1 event")

        harness.coordinator.log("After")
        #expect(model.hiddenEntryCount == 1)
        #expect(model.logSummary == "1 event")
    }

    @Test("with the detailed log shown, detailed entries after a pause count as hidden")
    func hiddenCountsIncludeShownDetailedEntries() throws {
        let (harness, model) = try makeModel()
        model.showsDetailedLog = true
        harness.coordinator.log("Before")
        model.isPaused = true

        harness.coordinator.logDetail("Trace after pause")
        #expect(model.hiddenEntryCount == 1)

        harness.coordinator.log("After")
        #expect(model.hiddenEntryCount == 2)
        #expect(model.logRows.map(\.message) == ["Before"])
    }

    @Test("toggling the detailed log while paused updates the frozen rows")
    func toggleWhilePaused() throws {
        let (harness, model) = try makeModel()
        harness.coordinator.log("Normal")
        harness.coordinator.logDetail("Trace")
        model.isPaused = true

        #expect(model.logRows.map(\.message) == ["Normal"])
        model.showsDetailedLog = true
        #expect(model.logRows.map(\.message) == ["Trace", "Normal"])
        model.showsDetailedLog = false
        #expect(model.logRows.map(\.message) == ["Normal"])
    }

    @Test("the hidden cutoff comes from the unfiltered frozen entries")
    func hiddenCutoffUsesUnfilteredFrozenEntries() throws {
        let (harness, model) = try makeModel()
        harness.coordinator.log("Before")
        harness.coordinator.logDetail("Trace before pause")
        model.showsDetailedLog = true
        model.isPaused = true
        harness.coordinator.log("After")

        #expect(model.logRows.map(\.message) == ["Trace before pause", "Before"])
        #expect(model.hiddenEntryCount == 1)
    }

    @Test("detailed entries are recorded while the setting is off")
    func detailedEntriesRecordedWhileOff() throws {
        let (harness, model) = try makeModel()
        #expect(model.showsDetailedLog == false)

        harness.coordinator.logDetail("Trace")

        #expect(harness.coordinator.eventLog.entries.map(\.message) == ["Trace"])
        #expect(harness.coordinator.eventLog.entries.first?.detailed == true)
        #expect(model.logRows.isEmpty)
    }

    @Test("clear empties normal and detailed entries, also while paused")
    func clearRemovesDetailedEntries() throws {
        let (harness, model) = try makeModel()
        harness.coordinator.log("Normal")
        harness.coordinator.logDetail("Trace")
        model.showsDetailedLog = true
        model.isPaused = true
        harness.coordinator.logDetail("Trace after pause")

        model.clearLog()

        #expect(harness.coordinator.eventLog.entries.isEmpty)
        #expect(model.logRows.isEmpty)
        #expect(model.hiddenEntryCount == 0)
        #expect(model.logSummary == "No events")
    }

    @Test("clear is disabled when only hidden detailed entries exist")
    func canClearIgnoresHiddenDetailedEntries() throws {
        let (harness, model) = try makeModel()
        #expect(model.canClearLog == false)

        harness.coordinator.logDetail("Trace")
        #expect(model.canClearLog == false)

        model.showsDetailedLog = true
        #expect(model.canClearLog)
    }

    @Test("clear is enabled for visible rows and for new entries hidden by pausing")
    func canClearWithVisibleOrPausedEntries() throws {
        let (harness, model) = try makeModel()
        model.isPaused = true
        harness.coordinator.log("After pause")

        #expect(model.logRows.isEmpty)
        #expect(model.canClearLog)

        model.isPaused = false
        #expect(model.canClearLog)
    }
}
