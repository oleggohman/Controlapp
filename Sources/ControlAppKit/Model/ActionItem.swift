import Foundation

/// Identifier of an action type (e.g. "openURL", "mute"). Concrete values are declared by action performers.
public struct ActionType: RawRepresentable, Codable, Hashable, Sendable, ExpressibleByStringLiteral {
    public let rawValue: String

    public init(rawValue: String) { self.rawValue = rawValue }
    public init(_ rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { self.rawValue = value }

    // Encode as a bare string rather than {"rawValue": ...}.
    public init(from decoder: Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// Transition phase in which an action fires.
public enum ActionWhen: String, Codable, CaseIterable, Hashable, Sendable {
    case arrival
    case departure
    case both
}

/// An action attached to a context, fired on arrival and/or departure.
public struct ActionItem: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var type: ActionType
    /// Type-specific parameters (e.g. ["url": "https://..."]).
    public var parameter: [String: String]
    public var contextID: UUID
    public var when: ActionWhen
    /// Seconds to wait before firing, relative to its phase.
    public var delay: TimeInterval
    public var enabled: Bool
    public var description: String

    public init(
        id: UUID = UUID(),
        type: ActionType,
        parameter: [String: String] = [:],
        contextID: UUID,
        when: ActionWhen = .arrival,
        delay: TimeInterval = 0,
        enabled: Bool = true,
        description: String = ""
    ) {
        self.id = id
        self.type = type
        self.parameter = parameter
        self.contextID = contextID
        self.when = when
        self.delay = delay
        self.enabled = enabled
        self.description = description
    }

    /// Longest delay an action may have (one day). The editor allows less; this bounds hand-edited files.
    public static let maximumDelay: TimeInterval = 86_400

    /// Longest `timeout` (seconds, one hour) a script action may ask for, so a script is always killed in the end.
    public static let maximumTimeout: TimeInterval = 3600

    /// False for a negative, non-finite or longer than `maximumDelay` delay (possible only in a hand-edited
    /// file); such actions never run.
    public var hasValidDelay: Bool {
        delay.isFinite && delay >= 0 && delay <= Self.maximumDelay
    }
}
