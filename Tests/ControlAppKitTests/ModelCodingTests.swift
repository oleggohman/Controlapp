import Foundation
import Testing
@testable import ControlAppKit

@Suite("Model coding and defaults")
struct ModelCodingTests {
    private func roundTrip<T: Codable & Equatable>(_ value: T) throws -> T {
        let data = try JSONEncoder().encode(value)
        return try JSONDecoder().decode(T.self, from: data)
    }

    @Test("ContextItem round-trips")
    func contextItem() throws {
        let item = ContextItem(parentID: UUID(), name: "Office", iconColor: .purple)
        #expect(try roundTrip(item) == item)
    }

    @Test("ContextItem defaults to blue icon and no parent")
    func contextItemDefaults() {
        let item = ContextItem(name: "Home")
        #expect(item.parentID == nil)
        #expect(item.iconColor == .blue)
    }

    @Test("Rule round-trips")
    func rule() throws {
        let rule = Rule(
            type: RuleType("wifi"),
            objects: [["ssid": "HomeNet"], ["ssid": "HomeNet-5G"]],
            contextID: UUID(),
            confidence: 0.6,
            description: "Home WiFi",
            negate: true,
            enabled: false
        )
        #expect(try roundTrip(rule) == rule)
    }

    @Test("Rule defaults and confidence clamping")
    func ruleDefaults() {
        let rule = Rule(type: RuleType("time"), contextID: UUID())
        #expect(rule.confidence == 0.75)
        #expect(rule.negate == false)
        #expect(rule.enabled)
        #expect(rule.objects == [[:]])
        #expect(Rule(type: RuleType("time"), contextID: UUID(), confidence: 1.5).confidence == 1)
        #expect(Rule(type: RuleType("time"), contextID: UUID(), confidence: -0.2).confidence == 0)
    }

    @Test("ActionItem round-trips")
    func actionItem() throws {
        let action = ActionItem(
            type: ActionType("openURL"),
            objects: [["url": "https://example.com"]],
            contextID: UUID(),
            when: .departure,
            delay: 2.5,
            enabled: false,
            description: "Open site"
        )
        #expect(try roundTrip(action) == action)
    }

    @Test("ActionItem defaults")
    func actionDefaults() {
        let action = ActionItem(type: ActionType("speak"), contextID: UUID())
        #expect(action.when == .arrival)
        #expect(action.delay == 0)
        #expect(action.enabled)
        #expect(action.objects == [[:]])
    }

    @Test("a delay is valid from 0 to one day")
    func actionDelayBounds() {
        func isValid(_ delay: TimeInterval) -> Bool {
            ActionItem(type: ActionType("speak"), contextID: UUID(), delay: delay).hasValidDelay
        }
        #expect(isValid(0))
        #expect(isValid(86_400))
        #expect(!isValid(86_401))
        // Finite, but more seconds than `Duration` can hold.
        #expect(!isValid(1e19))
        #expect(!isValid(-1))
        #expect(!isValid(.nan))
        #expect(!isValid(.infinity))
    }

    @Test("ActionWhen encodes as stable strings")
    func actionWhenRawValues() throws {
        let data = try JSONEncoder().encode([ActionWhen.arrival, .departure, .both])
        #expect(String(decoding: data, as: UTF8.self) == #"["arrival","departure","both"]"#)
    }

    @Test("RuleType, ActionType and SourceID encode as plain strings")
    func identifierEncoding() throws {
        #expect(String(decoding: try JSONEncoder().encode(RuleType("wifi")), as: UTF8.self) == #""wifi""#)
        #expect(String(decoding: try JSONEncoder().encode(ActionType("mute")), as: UTF8.self) == #""mute""#)
        #expect(String(decoding: try JSONEncoder().encode(SourceID("power")), as: UTF8.self) == #""power""#)
    }

    @Test("Settings defaults match the plan")
    func settingsDefaults() {
        let s = Settings()
        #expect(s.enableSwitching)
        #expect(s.switchSmoothing)
        #expect(s.minimumConfidence == 0.75)
        #expect(s.useDefaultContext == false)
        #expect(s.defaultContextID == nil)
        #expect(s.allowMultipleActiveContexts == false)
        #expect(s.restorePersistentContext)
        #expect(s.persistentContextIDs.isEmpty)
        #expect(s.updateInterval == 10)
        #expect(s.menuBarDisplay == .iconAndName)
        #expect(s.enabledSources.isEmpty)
        #expect(s.notificationsEnabled)
        #expect(s.startAtLogin == false)
        #expect(s.detailedLog == false)
    }

    @Test("Settings with every field changed from its default round-trips")
    func settingsRoundTrip() throws {
        var s = Settings()
        s.enableSwitching = false
        s.switchSmoothing = false
        s.restorePersistentContext = false
        s.notificationsEnabled = false
        s.minimumConfidence = 0.9
        s.useDefaultContext = true
        s.defaultContextID = UUID()
        s.allowMultipleActiveContexts = true
        s.persistentContextIDs = [UUID(), UUID()]
        s.updateInterval = 30
        s.menuBarDisplay = .iconOnly
        s.enabledSources = [SourceID("wifi"), SourceID("power")]
        s.startAtLogin = true
        s.detailedLog = true
        // A field added later fails here until this test changes it too, so the hand-written encoder is
        // checked for it by the round trip below.
        let defaults = Dictionary(uniqueKeysWithValues: Mirror(reflecting: Settings()).children.map {
            ($0.label ?? "", String(describing: $0.value))
        })
        let unchanged = Mirror(reflecting: s).children
            .filter { defaults[$0.label ?? ""] == String(describing: $0.value) }
            .map { $0.label ?? "" }
        #expect(unchanged.isEmpty, "fields left at their default: \(unchanged)")
        #expect(try roundTrip(s) == s)
    }

    @Test("Settings encoding omits detailed log while false to keep the legacy shape")
    func settingsEncodingOmitsDefaultDetailedLog() throws {
        func object(_ settings: Settings) throws -> [String: Any] {
            let data = try JSONEncoder().encode(settings)
            return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        }

        #expect(try object(Settings())["detailedLog"] == nil)
        var enabled = Settings()
        enabled.detailedLog = true
        #expect(try object(enabled)["detailedLog"] as? Bool == true)
    }

    @Test("Settings decoding clamps the minimum confidence to its allowed range")
    func settingsClampsMinimumConfidence() throws {
        func decoded(_ value: String) throws -> Double {
            let json = "{\"minimumConfidence\":\(value)}"
            return try JSONDecoder().decode(Settings.self, from: Data(json.utf8)).minimumConfidence
        }
        #expect(try decoded("1.5") == 1.0)
        #expect(try decoded("0.1") == 0.5)
        #expect(try decoded("-2") == 0.5)
        #expect(try decoded("0.8") == 0.8)
    }

    @Test("Settings decoding clamps the update interval to its allowed range")
    func settingsClampsUpdateInterval() throws {
        func decoded(_ value: String) throws -> TimeInterval {
            let json = "{\"updateInterval\":\(value)}"
            return try JSONDecoder().decode(Settings.self, from: Data(json.utf8)).updateInterval
        }
        #expect(try decoded("1e19") == 300)
        #expect(try decoded("301") == 300)
        #expect(try decoded("0") == 1)
        #expect(try decoded("-5") == 1)
        #expect(try decoded("30") == 30)
    }

    @Test("Settings decoding fills missing keys with defaults")
    func settingsPartialDecode() throws {
        let json = #"{"minimumConfidence":0.5,"menuBarDisplay":"nameOnly"}"#
        let s = try JSONDecoder().decode(Settings.self, from: Data(json.utf8))
        var expected = Settings()
        expected.minimumConfidence = 0.5
        expected.menuBarDisplay = .nameOnly
        #expect(s == expected)
        #expect(s.detailedLog == false)
    }

    @Test("Settings decoding defaults detailed log to false when the key is absent")
    func settingsLegacyDecodeDetailedLog() throws {
        let json = #"{"enableSwitching":false}"#
        let s = try JSONDecoder().decode(Settings.self, from: Data(json.utf8))
        #expect(s.detailedLog == false)
    }
}

/// The 1.1.0 persisted schema: `objects` plus a legacy `parameter` that ControlApp 1.0.0 can read.
@Suite("Rule and action schema (objects + legacy parameter)")
struct PersistedSchemaTests {
    private let contextID = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!

    /// Repository fixtures written in the 1.0.0 shape (outside the test target, so SwiftPM ignores them).
    static let fixturesDirectory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("Fixtures/v1.0.0", isDirectory: true)

    private func ruleJSON(_ fields: String) -> Data {
        Data("""
        {"id":"A0000000-0000-0000-0000-000000000001","type":"wifiSSID",\(fields)
         "contextID":"\(contextID.uuidString)","confidence":0.5,"description":"","negate":false,"enabled":true}
        """.utf8)
    }

    private func actionJSON(_ type: String, _ fields: String) -> Data {
        Data("""
        {"id":"B0000000-0000-0000-0000-000000000001","type":"\(type)",\(fields)
         "contextID":"\(contextID.uuidString)","when":"arrival","delay":0,"enabled":true,"description":""}
        """.utf8)
    }

    /// Top-level JSON dictionary of an encoded value.
    private func encodedDictionary<T: Encodable>(_ value: T) throws -> [String: Any] {
        let data = try JSONEncoder().encode(value)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    // MARK: Decoding

    @Test("a 1.0.0 rule's parameter becomes its only object")
    func legacyRuleDecodes() throws {
        let rule = try JSONDecoder().decode(Rule.self, from: ruleJSON(#""parameter":{"ssid":"HomeNet"},"#))
        #expect(rule.objects == [["ssid": "HomeNet"]])
    }

    @Test("a 1.0.0 rule with an empty parameter decodes to one empty object")
    func legacyEmptyParameterDecodes() throws {
        let rule = try JSONDecoder().decode(Rule.self, from: ruleJSON(#""parameter":{},"#))
        #expect(rule.objects == [[:]])
    }

    @Test("a 1.0.0 microphone CSV becomes one object per bundle ID, in order")
    func legacyMicrophoneDecodes() throws {
        let json = Data("""
        {"id":"A0000000-0000-0000-0000-000000000001","type":"microphoneInUse",
         "parameter":{"bundleIDs":"us.zoom.xos, com.tinyspeck.slackmacgap\\ncom.apple.FaceTime,US.ZOOM.XOS"},
         "contextID":"\(contextID.uuidString)","confidence":0.5,"description":"","negate":false,"enabled":true}
        """.utf8)
        let rule = try JSONDecoder().decode(Rule.self, from: json)
        #expect(rule.objects == [
            ["bundleID": "us.zoom.xos"], ["bundleID": "com.tinyspeck.slackmacgap"], ["bundleID": "com.apple.FaceTime"],
        ])
    }

    @Test("objects win over a conflicting legacy parameter")
    func objectsTakePrecedence() throws {
        let rule = try JSONDecoder().decode(Rule.self, from: ruleJSON(
            #""objects":[{"ssid":"A"},{"ssid":"B"}],"parameter":{"ssid":"Other"},"#))
        #expect(rule.objects == [["ssid": "A"], ["ssid": "B"]])
        let action = try JSONDecoder().decode(ActionItem.self, from: actionJSON("openURL",
            #""objects":[{"url":"https://a.example"}],"parameter":{"url":"https://other.example"},"#))
        #expect(action.objects == [["url": "https://a.example"]])
    }

    @Test("a rule or action without objects and parameter fails to decode, as in 1.0.0")
    func missingBothKeysThrows() {
        #expect(throws: (any Error).self) { try JSONDecoder().decode(Rule.self, from: ruleJSON("")) }
        #expect(throws: (any Error).self) {
            try JSONDecoder().decode(ActionItem.self, from: actionJSON("mute", ""))
        }
    }

    @Test("a 1.0.0 action's parameter becomes its only object")
    func legacyActionDecodes() throws {
        let json = actionJSON("openApplication", #""parameter":{"bundleID":"com.apple.Safari"},"#)
        let action = try JSONDecoder().decode(ActionItem.self, from: json)
        #expect(action.objects == [["bundleID": "com.apple.Safari"]])
    }

    // MARK: Encoding

    @Test("objects are encoded in row order and the legacy parameter is the first object incl. name")
    func encodesObjectsAndLegacyParameter() throws {
        let rule = Rule(type: .runningApplication,
                        objects: [["bundleID": "com.apple.mail", "name": "Mail"],
                                  ["bundleID": "com.apple.Safari", "name": "Safari"]],
                        contextID: contextID)
        let dictionary = try encodedDictionary(rule)
        #expect(dictionary["objects"] as? [[String: String]] == rule.objects)
        #expect(dictionary["parameter"] as? [String: String] == ["bundleID": "com.apple.mail", "name": "Mail"])

        let action = ActionItem(type: .openApplication,
                                objects: [["bundleID": "com.apple.Safari", "name": "Safari"],
                                          ["bundleID": "com.apple.mail", "name": "Mail"]],
                                contextID: contextID)
        let actionDictionary = try encodedDictionary(action)
        #expect(actionDictionary["objects"] as? [[String: String]] == action.objects)
        #expect(actionDictionary["parameter"] as? [String: String]
                == ["bundleID": "com.apple.Safari", "name": "Safari"])
    }

    @Test("a microphone rule's legacy parameter lists every bundle ID as CSV")
    func encodesMicrophoneLegacyCSV() throws {
        let rule = Rule(type: .microphoneInUse,
                        objects: [["bundleID": "us.zoom.xos", "name": "zoom.us"],
                                  ["bundleID": "com.tinyspeck.slackmacgap", "name": "Slack"]],
                        contextID: contextID)
        let dictionary = try encodedDictionary(rule)
        #expect(dictionary["parameter"] as? [String: String] == ["bundleIDs": "us.zoom.xos,com.tinyspeck.slackmacgap"])
        #expect(dictionary["objects"] as? [[String: String]] == rule.objects)
    }

    @Test("an item without parameters still encodes an empty legacy parameter (required by 1.0.0)")
    func encodesEmptyLegacyParameter() throws {
        let dictionary = try encodedDictionary(ActionItem(type: .pauseMusic, contextID: contextID))
        #expect(dictionary["parameter"] as? [String: String] == [:])
        #expect(dictionary["objects"] as? [[String: String]] == [[:]])
        let ruleDictionary = try encodedDictionary(Rule(type: .power, objects: [], contextID: contextID))
        #expect(ruleDictionary["parameter"] as? [String: String] == [:])
    }

    @Test("multi-object rules and actions round-trip")
    func multiObjectRoundTrip() throws {
        let rules = [
            Rule(type: .timeOfDay,
                 objects: [["day": "weekday", "start": "09:00", "end": "12:00"],
                           ["day": "weekday", "start": "13:00", "end": "18:00"]],
                 contextID: contextID, negate: true),
            Rule(type: .microphoneInUse,
                 objects: [["bundleID": "us.zoom.xos", "name": "zoom.us"], ["bundleID": "com.apple.FaceTime"]],
                 contextID: contextID),
        ]
        let actions = [ActionItem(type: .quitApplication,
                                  objects: [["bundleID": "com.apple.mail", "name": "Mail"],
                                            ["bundleID": "com.apple.Music"]],
                                  contextID: contextID, when: .both, delay: 3)]
        #expect(try JSONDecoder().decode([Rule].self, from: JSONEncoder().encode(rules)) == rules)
        #expect(try JSONDecoder().decode([ActionItem].self, from: JSONEncoder().encode(actions)) == actions)
    }

    // MARK: Compatibility with 1.0.0

    @Test("1.1.0 files decode with the 1.0.0 model, keeping the first object of every item")
    func downgradeDecodes() throws {
        let rules = [
            Rule(type: .wifiSSID, objects: [["ssid": "Home"], ["ssid": "Home-5G"]], contextID: contextID,
                 confidence: 0.9, description: "Home", negate: true, enabled: false),
            Rule(type: .microphoneInUse,
                 objects: [["bundleID": "us.zoom.xos", "name": "zoom.us"],
                           ["bundleID": "com.tinyspeck.slackmacgap", "name": "Slack"]],
                 contextID: contextID),
            Rule(type: .power, contextID: contextID),
        ]
        let actions = [
            ActionItem(type: .openApplication,
                       objects: [["bundleID": "com.apple.Safari", "name": "Safari"], ["bundleID": "com.apple.mail"]],
                       contextID: contextID, when: .departure, delay: 1.5, enabled: false, description: "Apps"),
            ActionItem(type: .pauseMusic, contextID: contextID),
        ]
        let legacyRules = try JSONDecoder().decode([Rule100].self, from: JSONEncoder().encode(rules))
        let legacyActions = try JSONDecoder().decode([ActionItem100].self, from: JSONEncoder().encode(actions))

        #expect(legacyRules.map(\.parameter) == [
            ["ssid": "Home"],
            ["bundleIDs": "us.zoom.xos,com.tinyspeck.slackmacgap"],
            [:],
        ])
        #expect(legacyRules[0].id == rules[0].id && legacyRules[0].type == .wifiSSID)
        #expect(legacyRules[0].confidence == 0.9 && legacyRules[0].description == "Home")
        #expect(legacyRules[0].negate && !legacyRules[0].enabled && legacyRules[0].contextID == contextID)
        #expect(legacyActions.map(\.parameter) == [["bundleID": "com.apple.Safari", "name": "Safari"], [:]])
        #expect(legacyActions[0].when == .departure && legacyActions[0].delay == 1.5)
        #expect(!legacyActions[0].enabled && legacyActions[0].description == "Apps")
    }

    @Test("the 1.0.0 fixture files really are in the 1.0.0 shape")
    func fixturesMatchLegacyModel() throws {
        let rules = try Data(contentsOf: Self.fixturesDirectory.appendingPathComponent("rules.json"))
        let actions = try Data(contentsOf: Self.fixturesDirectory.appendingPathComponent("actions.json"))
        #expect(try JSONDecoder().decode([Rule100].self, from: rules).count == 4)
        #expect(try JSONDecoder().decode([ActionItem100].self, from: actions).count == 3)
    }

    @Test("1.0.0 rules.json and actions.json load through ConfigStore")
    func fixturesLoadThroughConfigStore() throws {
        // Load a copy: a decode failure would rename the file to .bak.
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PersistedSchemaTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        for name in ["rules.json", "actions.json"] {
            try FileManager.default.copyItem(at: Self.fixturesDirectory.appendingPathComponent(name),
                                             to: directory.appendingPathComponent(name))
        }

        let result = ConfigStore(directory: directory).load()

        #expect(result.errors.isEmpty)
        let rules = result.configuration.rules
        #expect(rules.map(\.type) == [.wifiSSID, .microphoneInUse, .runningApplication, .timeOfDay])
        #expect(rules.map(\.objects) == [
            [["ssid": "HomeNet"]],
            [["bundleID": "us.zoom.xos"], ["bundleID": "com.tinyspeck.slackmacgap"],
             ["bundleID": "com.apple.FaceTime"]],
            [["bundleID": "com.apple.Safari"]],
            [["day": "weekday", "start": "09:00", "end": "18:00"]],
        ])
        #expect(rules[2].negate && !rules[2].enabled && rules[2].confidence == 0.6)
        let actions = result.configuration.actions
        #expect(actions.map(\.type) == [.openApplication, .pauseMusic, .mute])
        #expect(actions.map(\.objects) == [[["bundleID": "com.tinyspeck.slackmacgap"]], [[:]], [["state": "on"]]])
        #expect(actions[1].delay == 2.5 && actions[1].when == .departure)
    }

    @Test("1.0.0 contexts.json and settings.json load through ConfigStore and are saved back in the same shape")
    func contextAndSettingsFixturesRoundTrip() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PersistedSchemaTests-\(UUID().uuidString)", isDirectory: true)
        let saved = directory.appendingPathComponent("saved", isDirectory: true)
        try FileManager.default.createDirectory(at: saved, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let names = ["contexts.json", "settings.json"]
        for name in names {
            try FileManager.default.copyItem(at: Self.fixturesDirectory.appendingPathComponent(name),
                                             to: directory.appendingPathComponent(name))
        }

        let result = ConfigStore(directory: directory).load()

        #expect(result.errors.isEmpty)
        let contexts = result.configuration.contexts
        let home = UUID(uuidString: "11111111-1111-1111-1111-111111111111")
        let work = UUID(uuidString: "22222222-2222-2222-2222-222222222222")
        let office = UUID(uuidString: "33333333-3333-3333-3333-333333333333")
        #expect(contexts.map(\.name) == ["Home", "Work", "Office"])
        #expect(contexts.map(\.iconColor) == [.blue, .orange, .darkMutedGray])
        #expect(contexts.map(\.parentID) == [nil, nil, home])
        let settings = result.configuration.settings
        #expect(!settings.enableSwitching && !settings.switchSmoothing && settings.minimumConfidence == 0.6)
        #expect(settings.useDefaultContext && settings.defaultContextID == work)
        #expect(settings.allowMultipleActiveContexts && !settings.restorePersistentContext)
        #expect(settings.persistentContextIDs == Set([office].compactMap { $0 }))
        #expect(settings.updateInterval == 30 && settings.menuBarDisplay == .nameOnly)
        #expect(settings.enabledSources == ["power", "wifi"])
        #expect(!settings.notificationsEnabled && settings.startAtLogin)

        // What 1.1.0 writes is what 1.0.0 wrote, key for key, so 1.0.0 reads it after a downgrade.
        try ConfigStore(directory: saved).save(result.configuration)
        for name in names {
            let fixture = try Self.canonicalJSON(Self.fixturesDirectory.appendingPathComponent(name))
            let written = try Self.canonicalJSON(saved.appendingPathComponent(name))
            #expect(written == fixture, "\(name) changed shape")
        }
    }

    /// The JSON file as Foundation objects, with string arrays sorted (sets are written in any order).
    private static func canonicalJSON(_ url: URL) throws -> NSObject? {
        func canonical(_ value: Any) -> Any {
            if let strings = value as? [String] { return strings.sorted() }
            if let array = value as? [Any] { return array.map(canonical) }
            if let dictionary = value as? [String: Any] { return dictionary.mapValues(canonical) }
            return value
        }
        return canonical(try JSONSerialization.jsonObject(with: Data(contentsOf: url))) as? NSObject
    }
}

// MARK: - ControlApp 1.0.0 model (copied from 183a544, renamed), used to prove downgrade compatibility

private struct Rule100: Identifiable, Codable, Hashable, Sendable {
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

    private static func clamp(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(max(value, 0), 1)
    }
}

private struct ActionItem100: Identifiable, Codable, Hashable, Sendable {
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
}
