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
///
/// Persisted as `objects` plus a legacy `parameter` (the first object) so ControlApp 1.0.0 can still read the
/// file. Decoding prefers `objects` and falls back to `parameter`.
public struct ActionItem: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var type: ActionType
    /// Type-specific parameter sets in row order (e.g. [["url": "https://..."]]). Application actions take one
    /// object per app; every other type exactly one.
    public var objects: [[String: String]]
    public var contextID: UUID
    public var when: ActionWhen
    /// Seconds to wait before firing, relative to its phase.
    public var delay: TimeInterval
    public var enabled: Bool
    public var description: String

    public init(
        id: UUID = UUID(),
        type: ActionType,
        objects: [[String: String]] = [[:]],
        contextID: UUID,
        when: ActionWhen = .arrival,
        delay: TimeInterval = 0,
        enabled: Bool = true,
        description: String = ""
    ) {
        self.id = id
        self.type = type
        self.objects = objects
        self.contextID = contextID
        self.when = when
        self.delay = delay
        self.enabled = enabled
        self.description = description
    }

    private enum CodingKeys: String, CodingKey {
        case id, type, objects, parameter, contextID, when, delay, enabled, description
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        type = try container.decode(ActionType.self, forKey: .type)
        if let objects = try container.decodeIfPresent([[String: String]].self, forKey: .objects) {
            self.objects = objects
        } else {
            objects = [try container.decode([String: String].self, forKey: .parameter)]
        }
        contextID = try container.decode(UUID.self, forKey: .contextID)
        when = try container.decode(ActionWhen.self, forKey: .when)
        delay = try container.decode(TimeInterval.self, forKey: .delay)
        enabled = try container.decode(Bool.self, forKey: .enabled)
        description = try container.decode(String.self, forKey: .description)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(type, forKey: .type)
        try container.encode(objects, forKey: .objects)
        // What ControlApp 1.0.0 reads; always present because 1.0.0 requires the key.
        try container.encode(objects.first ?? [:], forKey: .parameter)
        try container.encode(contextID, forKey: .contextID)
        try container.encode(when, forKey: .when)
        try container.encode(delay, forKey: .delay)
        try container.encode(enabled, forKey: .enabled)
        try container.encode(description, forKey: .description)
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
