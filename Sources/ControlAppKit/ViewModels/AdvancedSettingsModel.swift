import Foundation
import Observation

/// One line of the event log viewer.
public struct LogRow: Identifiable, Hashable, Sendable {
    public var id: Int
    /// "HH:mm:ss".
    public var timeText: String
    public var level: LogLevel
    public var message: String
}

/// Backs the Advanced pane: multiple active contexts, the configuration folder and the event log
/// viewer (newest first, pausable, clearable).
@MainActor
@Observable
public final class AdvancedSettingsModel {
    /// While paused the visible log is frozen at the moment of pausing; new entries are only counted.
    public var isPaused = false {
        didSet {
            guard isPaused != oldValue else { return }
            frozenEntries = isPaused ? coordinator.eventLog.entries : nil
        }
    }

    @ObservationIgnored public let coordinator: ControlAppCoordinator
    private var frozenEntries: [LogEntry]?
    @ObservationIgnored private let timeFormatter: DateFormatter

    public init(coordinator: ControlAppCoordinator, timeZone: TimeZone = .current) {
        self.coordinator = coordinator
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "HH:mm:ss"
        timeFormatter = formatter
    }

    // MARK: Settings

    public var allowMultipleActiveContexts: Bool {
        get { coordinator.settings.allowMultipleActiveContexts }
        set {
            guard newValue != coordinator.settings.allowMultipleActiveContexts else { return }
            var settings = coordinator.settings
            settings.allowMultipleActiveContexts = newValue
            coordinator.updateSettings(settings)
        }
    }

    /// Show the verbose diagnostic trace in the event log; persisted in settings.json.
    public var showsDetailedLog: Bool {
        get { coordinator.settings.detailedLog }
        set {
            guard newValue != coordinator.settings.detailedLog else { return }
            var settings = coordinator.settings
            settings.detailedLog = newValue
            coordinator.updateSettings(settings)
        }
    }

    /// Folder holding contexts.json, rules.json, actions.json and settings.json.
    public var configurationDirectory: URL {
        coordinator.configurationDirectory
    }

    // MARK: Log

    /// Entries the log view shows: all normal entries, plus the detailed trace while it is enabled.
    /// A paused view keeps its frozen entries unfiltered, so toggling the setting while paused works.
    private var visibleEntries: [LogEntry] {
        (frozenEntries ?? coordinator.eventLog.entries).filter(isVisible)
    }

    /// Whether the log view shows `entry`: normal entries always, detailed ones while the setting is on.
    private func isVisible(_ entry: LogEntry) -> Bool {
        !entry.detailed || showsDetailedLog
    }

    /// Visible entries, newest first.
    public var logRows: [LogRow] {
        visibleEntries.reversed().map { entry in
            LogRow(id: entry.id, timeText: timeFormatter.string(from: entry.date), level: entry.level,
                   message: entry.message)
        }
    }

    /// Entries logged since pausing that are not shown yet. The cutoff id comes from the unfiltered
    /// frozen entries, so an entry hidden by the detailed filter cannot count as new.
    public var hiddenEntryCount: Int {
        guard let frozenEntries else { return 0 }
        let lastShown = frozenEntries.last?.id ?? -1
        return coordinator.eventLog.entries.filter { entry in
            entry.id > lastShown && isVisible(entry)
        }.count
    }

    /// "No events", "1 event", "12 events" (visible entries).
    public var logSummary: String {
        let count = visibleEntries.count
        switch count {
        case 0: return "No events"
        case 1: return "1 event"
        default: return "\(count) events"
        }
    }

    /// Whether Clear has anything to act on: visible rows, or new entries hidden by pausing. Entries
    /// hidden only by the detailed filter do not count, so Clear stays disabled whenever the view
    /// looks empty (matching the empty-state text).
    public var canClearLog: Bool {
        !visibleEntries.isEmpty || hiddenEntryCount > 0
    }

    /// Empties the coordinator's log; a paused view stays paused but shows nothing.
    public func clearLog() {
        coordinator.clearLog()
        if frozenEntries != nil {
            frozenEntries = []
        }
    }

    public static func title(for level: LogLevel) -> String {
        switch level {
        case .info: "Info"
        case .warning: "Warning"
        case .error: "Error"
        }
    }
}
