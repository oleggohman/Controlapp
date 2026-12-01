import ControlAppKit
import Foundation
import Testing

@Suite("App version label")
struct AppVersionTests {
    @Test("bundled: marketing version and build number")
    func bundled() {
        let info: [String: Any] = ["CFBundleShortVersionString": "7.8.9", "CFBundleVersion": "42"]
        #expect(AppVersion.displayText(info: info) == "Version 7.8.9 (42)")
    }

    @Test("missing or empty build number shows the marketing version alone")
    func missingBuild() {
        #expect(AppVersion.displayText(info: ["CFBundleShortVersionString": "7.8.9"]) == "Version 7.8.9")
        #expect(AppVersion.displayText(info: ["CFBundleShortVersionString": "7.8.9", "CFBundleVersion": "  "])
            == "Version 7.8.9")
    }

    @Test("unbundled (no info, no or empty marketing version) reads 'Development build'")
    func unbundled() {
        #expect(AppVersion.displayText(info: nil) == "Development build")
        #expect(AppVersion.displayText(info: [:]) == "Development build")
        #expect(AppVersion.displayText(info: ["CFBundleVersion": "42"]) == "Development build")
        #expect(AppVersion.displayText(info: ["CFBundleShortVersionString": ""]) == "Development build")
    }

    @Test("only an .app bundle's info dictionary counts; swift-run binaries are unbundled")
    func bundleInfo() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("AppVersionTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let info: [String: Any] = ["CFBundleIdentifier": "test.appversion",
                                   "CFBundleShortVersionString": "7.8.9", "CFBundleVersion": "42"]
        let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)

        let app = root.appendingPathComponent("Fixture.app/Contents")
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        try data.write(to: app.appendingPathComponent("Info.plist"))
        let appBundle = try #require(Bundle(url: root.appendingPathComponent("Fixture.app")))
        #expect(AppVersion.displayText(bundle: appBundle) == "Version 7.8.9 (42)")

        let plain = root.appendingPathComponent("debug")
        try FileManager.default.createDirectory(at: plain, withIntermediateDirectories: true)
        let plainBundle = try #require(Bundle(url: plain))
        #expect(AppVersion.displayText(bundle: plainBundle) == "Development build")
    }

    @Test("the shipped Info.plist yields 'Version <short> (<build>)'")
    func shippedPlist() throws {
        let data = try Data(contentsOf: InfoPlistTests.plistURL)
        let plist = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        let short = try #require(plist["CFBundleShortVersionString"] as? String)
        let build = try #require(plist["CFBundleVersion"] as? String)
        #expect(AppVersion.displayText(info: plist) == "Version \(short) (\(build))")
    }

    // MARK: Compact (icon rail)

    @Test("compact: marketing version over the build number in parentheses", arguments: [
        (["CFBundleShortVersionString": "1.2.0", "CFBundleVersion": "3"], "v1.2.0\n(3)"),
        (["CFBundleShortVersionString": " 7.8.9 ", "CFBundleVersion": " 42 "], "v7.8.9\n(42)"),
    ] as [([String: String], String)])
    func compactBundled(info: [String: String], expected: String) {
        #expect(AppVersion.compactText(info: info) == expected)
    }

    @Test("compact: missing or blank build number shows the marketing version alone")
    func compactMissingBuild() {
        #expect(AppVersion.compactText(info: ["CFBundleShortVersionString": "1.2.0"]) == "v1.2.0")
        #expect(AppVersion.compactText(info: ["CFBundleShortVersionString": "1.2.0", "CFBundleVersion": " "])
            == "v1.2.0")
    }

    @Test("compact: unbundled (no info, no or blank marketing version) reads 'Dev'")
    func compactUnbundled() {
        #expect(AppVersion.compactText(info: nil) == "Dev")
        #expect(AppVersion.compactText(info: [:]) == "Dev")
        #expect(AppVersion.compactText(info: ["CFBundleVersion": "42"]) == "Dev")
        #expect(AppVersion.compactText(info: ["CFBundleShortVersionString": "  "]) == "Dev")
    }

    @Test("compact: only an .app bundle's info dictionary counts")
    func compactBundleInfo() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("AppVersionTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let info: [String: Any] = ["CFBundleIdentifier": "test.appversion.compact",
                                   "CFBundleShortVersionString": "7.8.9", "CFBundleVersion": "42"]
        let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)

        let app = root.appendingPathComponent("Fixture.app/Contents")
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        try data.write(to: app.appendingPathComponent("Info.plist"))
        let appBundle = try #require(Bundle(url: root.appendingPathComponent("Fixture.app")))
        #expect(AppVersion.compactText(bundle: appBundle) == "v7.8.9\n(42)")

        let plain = root.appendingPathComponent("debug")
        try FileManager.default.createDirectory(at: plain, withIntermediateDirectories: true)
        let plainBundle = try #require(Bundle(url: plain))
        #expect(AppVersion.compactText(bundle: plainBundle) == "Dev")
    }

    @Test("compact: the shipped Info.plist yields 'v<short>' over '(<build>)'")
    func compactShippedPlist() throws {
        let data = try Data(contentsOf: InfoPlistTests.plistURL)
        let plist = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        let short = try #require(plist["CFBundleShortVersionString"] as? String)
        let build = try #require(plist["CFBundleVersion"] as? String)
        #expect(AppVersion.compactText(info: plist) == "v\(short)\n(\(build))")
    }
}
