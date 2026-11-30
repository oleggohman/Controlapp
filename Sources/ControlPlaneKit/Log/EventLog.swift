import Foundation

/// Severity of a log entry.
public enum LogLevel: String, Codable, CaseIterable, Hashable, Sendable {
    case info
    case warning
    case error
}

/// One line of the event log.
public struct LogEntry: Identifiable, Hashable, Sendable {
    /// Increasing sequence number, unique within one `EventLog`.
    public let id: Int
    public let date: Date
    public let level: LogLevel
    public let message: String
}

/// Ring buffer of recent events (context switches, action results, errors) for the Advanced pane.
public struct EventLog: Hashable, Sendable {
    public static let defaultCapacity = 500

    public let capacity: Int
    /// Oldest first; never longer than `capacity`.
    public private(set) var entries: [LogEntry] = []
    private var nextID = 0

    public init(capacity: Int = EventLog.defaultCapacity) {
        self.capacity = max(1, capacity)
    }

    /// Appends an entry, dropping the oldest ones beyond `capacity`.
    public mutating func append(_ message: String, level: LogLevel = .info, date: Date = Date()) {
        entries.append(LogEntry(id: nextID, date: date, level: level, message: message))
        nextID += 1
        if entries.count > capacity {
            entries.removeFirst(entries.count - capacity)
        }
    }

    public mutating func clear() {
        entries.removeAll()
    }
}
