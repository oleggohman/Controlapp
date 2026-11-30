import Foundation
import Testing

@Suite("App bundle Info.plist")
struct InfoPlistTests {
    /// Repository root, derived from this file's location (Tests/ControlPlaneKitTests/<file>).
    static let repoRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    static let plistURL = repoRoot.appendingPathComponent("Resources/Info.plist")

    private func loadPlist() throws -> [String: Any] {
        let data = try Data(contentsOf: Self.plistURL)
        let object = try PropertyListSerialization.propertyList(from: data, format: nil)
        return try #require(object as? [String: Any])
    }

    @Test("Info.plist parses as a dictionary")
    func parses() throws {
        _ = try loadPlist()
    }

    @Test("Bundle identifier is me.ohlz.ControlPlane")
    func bundleIdentifier() throws {
        #expect(try loadPlist()["CFBundleIdentifier"] as? String == "me.ohlz.ControlPlane")
    }

    @Test("Minimum system version is 15.0")
    func minimumSystemVersion() throws {
        #expect(try loadPlist()["LSMinimumSystemVersion"] as? String == "15.0")
    }

    @Test("App is a menu-bar agent (LSUIElement true)")
    func uiElement() throws {
        #expect(try loadPlist()["LSUIElement"] as? Bool == true)
    }

    @Test("Privacy usage descriptions are present and non-empty", arguments: [
        "NSLocationWhenInUseUsageDescription",
        "NSLocationUsageDescription",
        "NSAppleEventsUsageDescription",
    ])
    func usageDescription(key: String) throws {
        let value = try #require(try loadPlist()[key] as? String)
        #expect(!value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    @Test("Executable name matches the SwiftPM product")
    func executableName() throws {
        #expect(try loadPlist()["CFBundleExecutable"] as? String == "ControlPlaneApp")
    }
}
