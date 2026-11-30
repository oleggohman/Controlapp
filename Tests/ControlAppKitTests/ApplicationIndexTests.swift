import ControlAppKit
import Foundation
import Testing

private func app(_ bundleID: String, _ name: String) -> InstalledApplication {
    InstalledApplication(bundleID: bundleID, name: name,
                         url: URL(fileURLWithPath: "/Applications/\(name).app"))
}

@Suite("Application index")
struct ApplicationIndexTests {
    @Test("ranking: name prefix, then word prefix, then contains; ties by name")
    func ranking() {
        let index = ApplicationIndex(apps: [
            app("test.contains", "Keynote Remote"),       // contains "note"
            app("test.word.b", "Sticky Note"),            // word prefix
            app("test.prefix.b", "Notes Pro"),            // prefix
            app("test.word.a", "Apple Notes Helper"),     // word prefix
            app("test.prefix.a", "Notes"),                // prefix
            app("test.none", "Calendar"),
        ])
        #expect(index.search("note").map(\.bundleID) == [
            "test.prefix.a", "test.prefix.b", "test.word.a", "test.word.b", "test.contains",
        ])
    }

    @Test("search is case- and diacritic-insensitive in both directions")
    func caseAndDiacritics() {
        let index = ApplicationIndex(apps: [app("test.cafe", "Café Menu"), app("test.resume", "RÉSUMÉ Builder")])
        #expect(index.search("CAFE").map(\.bundleID) == ["test.cafe"])
        #expect(index.search("café").map(\.bundleID) == ["test.cafe"])
        #expect(index.search("resume").map(\.bundleID) == ["test.resume"])
        #expect(index.search("  menu ").map(\.bundleID) == ["test.cafe"])
    }

    @Test("search matches names only, never bundle IDs")
    func namesOnly() {
        let index = ApplicationIndex(apps: [app("us.zoom.xos", "zoom.us"), app("com.apple.Safari", "Safari")])
        #expect(index.search("apple").isEmpty)
        #expect(index.search("xos").isEmpty)
    }

    @Test("empty or blank query lists every app by name")
    func emptyQuery() {
        let index = ApplicationIndex(apps: [app("b", "beta"), app("a", "Alpha"), app("c", "Gamma")])
        #expect(index.search("").map(\.bundleID) == ["a", "b", "c"])
        #expect(index.search("   ").map(\.bundleID) == ["a", "b", "c"])
        #expect(index.search("zzz").isEmpty)
    }

    @Test("dedupe by bundle ID case-insensitively: the first occurrence wins; same names stay apart")
    func dedupe() {
        let first = app("com.example.Editor", "Editor")
        let index = ApplicationIndex(apps: [
            first,
            app("COM.EXAMPLE.EDITOR", "Editor copy"),
            app("com.other.Editor", "Editor"),
            app("", "No identifier"),
        ])
        #expect(index.apps.count == 2)
        #expect(index.apps.first == first)
        #expect(Set(index.search("editor").map(\.bundleID)) == ["com.example.Editor", "com.other.Editor"])
        #expect(index.search("copy").isEmpty)
    }

    @Test("lookup by bundle ID is case-insensitive")
    func lookup() {
        let safari = app("com.apple.Safari", "Safari")
        let index = ApplicationIndex(apps: [safari])
        #expect(index.application(bundleID: "com.apple.safari") == safari)
        #expect(index.application(bundleID: " com.apple.Safari ") == safari)
        #expect(index.application(bundleID: "com.apple.mail") == nil)
        #expect(index.application(bundleID: "") == nil)
    }
}

/// Returns a fixed answer per bundle ID and counts calls.
private final class FakeApplicationLookup: ApplicationLookup, @unchecked Sendable {
    var apps: [String: InstalledApplication]
    private(set) var calls: [String] = []

    init(_ apps: [String: InstalledApplication] = [:]) {
        self.apps = apps
    }

    func application(bundleID: String) -> InstalledApplication? {
        calls.append(bundleID)
        return apps[bundleID.lowercased()]
    }
}

@Suite("Application catalog")
@MainActor
struct ApplicationCatalogTests {
    @Test("display name: index, then workspace lookup, then stored name, then 'Unknown application'")
    func fallbackOrder() async {
        let lookup = FakeApplicationLookup([
            "com.example.both": app("com.example.both", "From lookup"),
            "com.example.lookup": app("com.example.lookup", "Lookup only"),
        ])
        let catalog = ApplicationCatalog(
            enumerator: FixedApplicationEnumerator([app("com.example.both", "From index")]), lookup: lookup)
        await catalog.refresh()

        #expect(catalog.displayName(bundleID: "COM.example.both", storedName: "Stored") == "From index")
        #expect(catalog.displayName(bundleID: "com.example.lookup", storedName: "Stored") == "Lookup only")
        #expect(catalog.displayName(bundleID: "com.example.gone", storedName: "Stored") == "Stored")
        #expect(catalog.displayName(bundleID: "com.example.gone", storedName: "  ") == "Unknown application")
        #expect(catalog.displayName(bundleID: "com.example.gone", storedName: nil) == "Unknown application")
        #expect(catalog.displayName(bundleID: "", storedName: nil) == "Unknown application")
        #expect(ApplicationCatalog.unknownName == "Unknown application")
    }

    @Test("blank names from the index or lookup fall through; the bundle ID is never the answer")
    func blankNames() async {
        let lookup = FakeApplicationLookup(["com.example.blank": app("com.example.blank", " ")])
        let catalog = ApplicationCatalog(
            enumerator: FixedApplicationEnumerator([app("com.example.blank", "")]), lookup: lookup)
        await catalog.refresh()
        #expect(catalog.displayName(bundleID: "com.example.blank", storedName: "Stored") == "Stored")
        #expect(catalog.displayName(bundleID: "com.example.blank", storedName: nil) == "Unknown application")
    }

    @Test("the index starts empty and refresh() rescans")
    func refresh() async {
        let enumerator = FixedApplicationEnumerator([app("com.example.one", "One")])
        let catalog = ApplicationCatalog(enumerator: enumerator, lookup: FakeApplicationLookup())
        #expect(catalog.index.apps.isEmpty)
        await catalog.refresh()
        #expect(catalog.index.apps.map(\.bundleID) == ["com.example.one"])
        #expect(catalog.application(bundleID: "COM.EXAMPLE.ONE")?.name == "One")
    }

    @Test("workspace lookups are cached until the next refresh")
    func lookupCache() async {
        let lookup = FakeApplicationLookup(["com.example.lookup": app("com.example.lookup", "Lookup")])
        let catalog = ApplicationCatalog(enumerator: FixedApplicationEnumerator([]), lookup: lookup)
        _ = catalog.displayName(bundleID: "com.example.lookup", storedName: nil)
        _ = catalog.displayName(bundleID: "COM.example.lookup", storedName: nil)
        _ = catalog.displayName(bundleID: "com.example.missing", storedName: nil)
        _ = catalog.displayName(bundleID: "com.example.missing", storedName: nil)
        #expect(lookup.calls.count == 2)
        await catalog.refresh()
        _ = catalog.displayName(bundleID: "com.example.lookup", storedName: nil)
        #expect(lookup.calls.count == 3)
    }

    @Test("the default catalog is inert: no apps and no workspace lookups")
    func inertDefault() async {
        let catalog = ApplicationCatalog.empty()
        await catalog.refresh()
        #expect(catalog.index.apps.isEmpty)
        #expect(catalog.displayName(bundleID: "com.apple.Safari", storedName: nil) == "Unknown application")
    }
}

@Suite("Application scanner")
struct ApplicationScannerTests {
    /// Writes a minimal `.app` bundle with the given Info.plist entries.
    @discardableResult
    private func makeApp(_ url: URL, info: [String: String]) throws -> URL {
        let contents = url.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try data.write(to: contents.appendingPathComponent("Info.plist"))
        return url
    }

    @Test("finds apps at the top level and one subfolder deep, follows app symlinks, names by priority")
    func scanTempDirectory() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ApplicationScannerTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let apps = root.appendingPathComponent("Applications", isDirectory: true)
        let elsewhere = root.appendingPathComponent("Elsewhere", isDirectory: true)

        try makeApp(apps.appendingPathComponent("Display.app"),
                    info: ["CFBundleIdentifier": "test.display", "CFBundleDisplayName": "Shown Name",
                           "CFBundleName": "Short"])
        try makeApp(apps.appendingPathComponent("Folder/Nested.app"),
                    info: ["CFBundleIdentifier": "test.nested", "CFBundleName": "Bundle Name",
                           "CFBundleDisplayName": " "])
        try makeApp(apps.appendingPathComponent("Plain Name.app"), info: ["CFBundleIdentifier": "test.plain"])
        // Not found: two folders deep, inside another app, without an identifier.
        try makeApp(apps.appendingPathComponent("Folder/Deeper/TooDeep.app"),
                    info: ["CFBundleIdentifier": "test.toodeep"])
        try makeApp(apps.appendingPathComponent("Display.app/Contents/Helpers/Helper.app"),
                    info: ["CFBundleIdentifier": "test.helper"])
        try makeApp(apps.appendingPathComponent("NoID.app"), info: ["CFBundleName": "No ID"])
        // An app symlinked into the folder (like /Applications/Safari.app) is found.
        let target = try makeApp(elsewhere.appendingPathComponent("Linked.app"),
                                 info: ["CFBundleIdentifier": "test.linked", "CFBundleName": "Linked"])
        try FileManager.default.createSymbolicLink(at: apps.appendingPathComponent("Linked.app"),
                                                   withDestinationURL: target)

        // The Finder "hidden" flag does not hide an app (macOS sets it on /Applications/Safari.app);
        // dot-files are skipped.
        var hidden = try makeApp(apps.appendingPathComponent("Flagged.app"),
                                 info: ["CFBundleIdentifier": "test.flagged", "CFBundleName": "Flagged"])
        var values = URLResourceValues()
        values.isHidden = true
        try hidden.setResourceValues(values)
        try makeApp(apps.appendingPathComponent(".Dotted.app"), info: ["CFBundleIdentifier": "test.dotted"])

        let scanner = FileSystemApplicationEnumerator(
            roots: [apps, root.appendingPathComponent("Missing", isDirectory: true)])
        let found = await scanner.applications()
        let byID = Dictionary(found.map { ($0.bundleID, $0) }, uniquingKeysWith: { first, _ in first })

        #expect(Set(byID.keys) == ["test.display", "test.nested", "test.plain", "test.linked", "test.flagged"])
        #expect(byID["test.display"]?.name == "Shown Name")
        #expect(byID["test.nested"]?.name == "Bundle Name")
        #expect(byID["test.plain"]?.name == "Plain Name")
        #expect(byID["test.linked"]?.name == "Linked")
        #expect(byID["test.nested"]?.url.lastPathComponent == "Nested.app")
    }

    @Test("the standard roots cover the system, local and user application folders")
    func standardRoots() {
        let paths = FileSystemApplicationEnumerator.standardRoots.map(\.path)
        #expect(paths.contains("/Applications"))
        #expect(paths.contains("/Applications/Utilities"))
        #expect(paths.contains("/System/Applications"))
        #expect(paths.contains("/System/Applications/Utilities"))
        #expect(paths.contains(FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Applications").path))
    }
}
