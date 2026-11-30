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
            parameter: ["ssid": "HomeNet"],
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
        #expect(rule.parameter.isEmpty)
        #expect(Rule(type: RuleType("time"), contextID: UUID(), confidence: 1.5).confidence == 1)
        #expect(Rule(type: RuleType("time"), contextID: UUID(), confidence: -0.2).confidence == 0)
    }

    @Test("ActionItem round-trips")
    func actionItem() throws {
        let action = ActionItem(
            type: ActionType("openURL"),
            parameter: ["url": "https://example.com"],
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
    }

    @Test("Settings round-trips")
    func settingsRoundTrip() throws {
        var s = Settings()
        s.enableSwitching = false
        s.minimumConfidence = 0.9
        s.useDefaultContext = true
        s.defaultContextID = UUID()
        s.allowMultipleActiveContexts = true
        s.persistentContextIDs = [UUID(), UUID()]
        s.updateInterval = 30
        s.menuBarDisplay = .iconOnly
        s.enabledSources = [SourceID("wifi"), SourceID("power")]
        s.startAtLogin = true
        #expect(try roundTrip(s) == s)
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
    }
}
