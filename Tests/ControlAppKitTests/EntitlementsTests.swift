import Foundation
import Testing

@Suite("App entitlements")
struct EntitlementsTests {
    static let entitlementsURL = InfoPlistTests.repoRoot.appendingPathComponent("Resources/ControlApp.entitlements")

    private func loadEntitlements() throws -> [String: Any] {
        let data = try Data(contentsOf: Self.entitlementsURL)
        let object = try PropertyListSerialization.propertyList(from: data, format: nil)
        return try #require(object as? [String: Any])
    }

    @Test("Hardened-runtime entitlements needed by the app are granted", arguments: [
        // AppleScript actions send Apple Events to other apps.
        "com.apple.security.automation.apple-events",
        // Reading the Wi-Fi SSID requires Location access.
        "com.apple.security.personal-information.location",
    ])
    func granted(key: String) throws {
        #expect(try loadEntitlements()[key] as? Bool == true)
    }

    @Test("Only the expected entitlements are present")
    func noExtraEntitlements() throws {
        #expect(Set(try loadEntitlements().keys) == [
            "com.apple.security.automation.apple-events",
            "com.apple.security.personal-information.location",
        ])
    }
}
