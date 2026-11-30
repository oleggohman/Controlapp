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
///
/// Persisted as `objects` plus a legacy `parameter` (the first object; for `microphoneInUse` every bundle ID as
/// CSV) so ControlApp 1.0.0 can still read the file. Decoding prefers `objects` and falls back to `parameter`.
public struct Rule: Identifiable, Codable, Hashable, Sendable {
    public static let defaultConfidence = 0.75

    public var id: UUID
    public var type: RuleType
    /// Type-specific parameter sets in row order (e.g. [["ssid": "Home"], ["ssid": "Home-5G"]]); the rule
    /// matches when any of them matches.
    public var objects: [[String: String]]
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
        objects: [[String: String]] = [[:]],
        contextID: UUID,
        confidence: Double = Rule.defaultConfidence,
        description: String = "",
        negate: Bool = false,
        enabled: Bool = true
    ) {
        self.id = id
        self.type = type
        self.objects = objects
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

    private enum CodingKeys: String, CodingKey {
        case id, type, objects, parameter, contextID, confidence, description, negate, enabled
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        type = try container.decode(RuleType.self, forKey: .type)
        if let objects = try container.decodeIfPresent([[String: String]].self, forKey: .objects) {
            self.objects = objects
        } else {
            let parameter = try container.decode([String: String].self, forKey: .parameter)
            objects = Self.objects(fromLegacy: parameter, type: type)
        }
        contextID = try container.decode(UUID.self, forKey: .contextID)
        // Assigned as decoded (no clamping), like the synthesized decoder of 1.0.0.
        confidence = try container.decode(Double.self, forKey: .confidence)
        description = try container.decode(String.self, forKey: .description)
        negate = try container.decode(Bool.self, forKey: .negate)
        enabled = try container.decode(Bool.self, forKey: .enabled)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(type, forKey: .type)
        try container.encode(objects, forKey: .objects)
        try container.encode(legacyParameter, forKey: .parameter)
        try container.encode(contextID, forKey: .contextID)
        try container.encode(confidence, forKey: .confidence)
        try container.encode(description, forKey: .description)
        try container.encode(negate, forKey: .negate)
        try container.encode(enabled, forKey: .enabled)
    }

    /// What ControlApp 1.0.0 reads: the first object, or for `microphoneInUse` all bundle IDs as CSV.
    /// Always present (1.0.0 requires the key), `[:]` when there are no objects.
    private var legacyParameter: [String: String] {
        guard type == .microphoneInUse else { return objects.first ?? [:] }
        let ids = objects.compactMap { $0[MicrophoneRule.bundleIDKey] }
        return [MicrophoneRule.legacyBundleIDsKey: ids.joined(separator: ",")]
    }

    /// A 1.0.0 `parameter` as objects: one object per bundle ID for `microphoneInUse`, otherwise the
    /// parameter itself.
    private static func objects(fromLegacy parameter: [String: String], type: RuleType) -> [[String: String]] {
        guard type == .microphoneInUse else { return [parameter] }
        let ids = MicrophoneRule.bundleIDs(from: parameter[MicrophoneRule.legacyBundleIDsKey])
        return ids.isEmpty ? [[:]] : ids.map { [MicrophoneRule.bundleIDKey: $0] }
    }
}
