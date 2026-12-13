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
    /// True for the verbose trace used while debugging; hidden by the event log's filter by default.
    public let detailed: Bool
}

/// Ring buffer of recent events (context switches, action results, errors) for the Advanced pane.
public struct EventLog: Hashable, Sendable {
    public static let defaultCapacity = 500
    public static let defaultDetailedCapacity = 500

    public let capacity: Int
    /// Maximum number of detailed entries kept alongside the normal ones.
    public let detailedCapacity: Int
    /// Oldest first; holds at most `capacity` normal entries plus `detailedCapacity` detailed entries.
    public private(set) var entries: [LogEntry] = []
    private var nextID = 0
    /// Number of normal and of detailed entries in `entries`, so an append needs no count of its own.
    private var normalCount = 0
    private var detailedCount = 0

    public init(capacity: Int = EventLog.defaultCapacity,
                detailedCapacity: Int = EventLog.defaultDetailedCapacity) {
        self.capacity = max(1, capacity)
        self.detailedCapacity = max(1, detailedCapacity)
    }

    /// Appends an entry, dropping the oldest entries of the same kind beyond its bound.
    public mutating func append(
        _ message: String, level: LogLevel = .info, detailed: Bool = false, date: Date = Date()
    ) {
        entries.append(LogEntry(id: nextID, date: date, level: level, message: message, detailed: detailed))
        nextID += 1
        if detailed { detailedCount += 1 } else { normalCount += 1 }
        // The bound held before this append, so at most the oldest entry of this kind is over it.
        guard (detailed ? detailedCount : normalCount) > (detailed ? detailedCapacity : capacity),
              let oldest = entries.firstIndex(where: { $0.detailed == detailed }) else { return }
        entries.remove(at: oldest)
        if detailed { detailedCount -= 1 } else { normalCount -= 1 }
    }

    public mutating func clear() {
        entries.removeAll()
        normalCount = 0
        detailedCount = 0
    }
}
