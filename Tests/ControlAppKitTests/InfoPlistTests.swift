import ControlAppKit
import Foundation
import Testing

@Suite("App bundle Info.plist")
struct InfoPlistTests {
    /// Repository root, derived from this file's location (Tests/ControlAppKitTests/<file>).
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

    @Test("Bundle identifier is me.ohlz.ControlApp")
    func bundleIdentifier() throws {
        #expect(try loadPlist()["CFBundleIdentifier"] as? String == "me.ohlz.ControlApp")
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
        #expect(try loadPlist()["CFBundleExecutable"] as? String == "ControlApp")
    }
    // scripts/bump-version.sh rewrites both values on every release, so only their shape is pinned here.
    @Test("Version is X.Y.Z with a positive integer build")
    func version() throws {
        let plist = try loadPlist()
        let short = try #require(plist["CFBundleShortVersionString"] as? String)
        #expect(SemanticVersion(short) != nil)
        let build = try #require(plist["CFBundleVersion"] as? String)
        #expect(Int(build).map { $0 >= 1 } == true)
    }

    @Test("App icon is AppIcon (Resources/AppIcon.icns)", arguments: ["CFBundleIconFile", "CFBundleIconName"])
    func appIcon(key: String) throws {
        #expect(try loadPlist()[key] as? String == "AppIcon")
    }

    @Test("Sparkle feed URL points at the GitHub Pages appcast")
    func sparkleFeedURL() throws {
        #expect(try loadPlist()["SUFeedURL"] as? String == "https://oleggohman.github.io/Controlapp/appcast.xml")
    }

    @Test("Sparkle public EdDSA key is a base64-encoded 32-byte key")
    func sparklePublicKey() throws {
        let key = try #require(try loadPlist()["SUPublicEDKey"] as? String)
        let decoded = try #require(Data(base64Encoded: key))
        #expect(decoded.count == 32)
    }

    @Test("Sparkle checks daily and asks before installing")
    func sparkleSchedule() throws {
        let plist = try loadPlist()
        #expect(plist["SUEnableAutomaticChecks"] as? Bool == true)
        #expect(plist["SUScheduledCheckInterval"] as? Int == 86400)
        #expect(plist["SUAutomaticallyUpdate"] as? Bool == false)
    }
}
