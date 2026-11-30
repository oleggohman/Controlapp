import Foundation

/// Identifier of a rule type (e.g. "wifi", "time"). Concrete values are declared by evidence sources.
public struct RuleType: RawRepresentable, Codable, Hashable, Sendable, ExpressibleByStringLiteral {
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

/// Identifier of an evidence source (e.g. "wifi", "power").
public struct SourceID: RawRepresentable, Codable, Hashable, Sendable, ExpressibleByStringLiteral {
    public let rawValue: String

    public init(rawValue: String) { self.rawValue = rawValue }
    public init(_ rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { self.rawValue = value }

    public init(from decoder: Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// A rule: when its evidence matches, it contributes `confidence` to `contextID`.
public struct Rule: Identifiable, Codable, Hashable, Sendable {
    public static let defaultConfidence = 0.75

    public var id: UUID
    public var type: RuleType
    /// Type-specific parameters (e.g. ["ssid": "HomeNet"]).
    public var parameter: [String: String]
    public var contextID: UUID
    /// Always within 0...1.
    public var confidence: Double {
        didSet { confidence = Self.clamp(confidence) }
    }
    public var description: String
    /// Inverts the match result.
    public var negate: Bool
    public var enabled: Bool

    public init(
        id: UUID = UUID(),
        type: RuleType,
        parameter: [String: String] = [:],
        contextID: UUID,
        confidence: Double = Rule.defaultConfidence,
        description: String = "",
        negate: Bool = false,
        enabled: Bool = true
    ) {
        self.id = id
        self.type = type
        self.parameter = parameter
        self.contextID = contextID
        self.confidence = Self.clamp(confidence)
        self.description = description
        self.negate = negate
        self.enabled = enabled
    }

    private static func clamp(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(max(value, 0), 1)
    }
}
