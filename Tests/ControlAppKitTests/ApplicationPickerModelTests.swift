import Foundation
import Testing
@testable import ControlAppKit

@Suite("ApplicationPickerModel")
@MainActor
struct ApplicationPickerModelTests {
    private static let apps = [
        InstalledApplication(bundleID: "com.apple.Safari", name: "Safari",
                             url: URL(fileURLWithPath: "/Applications/Safari.app")),
        InstalledApplication(bundleID: "com.tinyspeck.slackmacgap", name: "Slack",
                             url: URL(fileURLWithPath: "/Applications/Slack.app")),
        InstalledApplication(bundleID: "com.apple.screenshot.launcher", name: "Screenshot",
                             url: URL(fileURLWithPath: "/System/Applications/Utilities/Screenshot.app")),
        InstalledApplication(bundleID: "us.zoom.xos", name: "zoom.us",
                             url: URL(fileURLWithPath: "/Applications/zoom.us.app")),
        InstalledApplication(bundleID: "com.apple.FaceTime", name: "FaceTime",
                             url: URL(fileURLWithPath: "/System/Applications/FaceTime.app")),
    ]

    private func catalog(_ apps: [InstalledApplication] = apps) -> ApplicationCatalog {
        ApplicationCatalog(enumerator: FixedApplicationEnumerator(apps), lookup: FixedApplicationLookup(apps))
    }

    private func model(existing: [[String: String]] = [], apps: [InstalledApplication] = apps) async
        -> ApplicationPickerModel {
        let model = ApplicationPickerModel(catalog: catalog(apps), existing: existing)
        await model.refresh()
        return model
    }

    /// Writes a minimal `.app` bundle with the given Info.plist entries in a fresh folder (Bundle caches by path).
    private func makeBundle(named name: String, info: [String: String]) throws -> (URL, URL) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ApplicationPickerModelTests-\(UUID().uuidString)", isDirectory: true)
        let url = root.appendingPathComponent("\(name).app", isDirectory: true)
        let contents = url.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try data.write(to: contents.appendingPathComponent("Info.plist"))
        return (root, url)
    }

    @Test("the query filters and ranks results by name; rows show name and folder")
    func queryResults() async {
        let model = await model()
        model.query = "s"
        #expect(model.results.map(\.name) == ["Safari", "Screenshot", "Slack", "zoom.us"])
        #expect(model.results.map(\.folder) == ["Applications", "Utilities", "Applications", "Applications"])
        model.query = "face"
        #expect(model.results.map(\.name) == ["FaceTime"])
        model.query = ""
        #expect(model.results.count == Self.apps.count)
    }

    @Test("index is empty until refresh; refresh loads the catalog")
    func refreshLoads() async {
        let model = ApplicationPickerModel(catalog: catalog(), existing: [])
        #expect(model.results.isEmpty)
        // Not yet scanned: "looking", never "nothing found".
        #expect(model.emptyStateText == "Looking for applications…")
        await model.refresh()
        #expect(model.results.count == Self.apps.count)
        #expect(!model.isLoading)
    }

    @Test("a catalog seeded with an index shows results before any refresh (previews)")
    func seededCatalog() {
        let seeded = ApplicationCatalog(enumerator: FixedApplicationEnumerator(), lookup: FixedApplicationLookup(),
                                        index: ApplicationIndex(apps: Self.apps))
        let model = ApplicationPickerModel(catalog: seeded, existing: [])
        model.query = "slack"
        #expect(model.results.map(\.name) == ["Slack"])
    }

    @Test("apps already in the list are marked added, compared by bundle ID case-insensitively")
    func addedState() async {
        let model = await model(existing: [["bundleID": "COM.TINYSPECK.SLACKMACGAP", "name": "Slack"], [:]])
        model.query = "s"
        #expect(model.results.filter(\.isAdded).map(\.name) == ["Slack"])
        #expect(model.isAdded(bundleID: " com.tinyspeck.slackmacgap "))
        #expect(!model.isAdded(bundleID: ""))
    }

    @Test("selecting a result returns the row object; an added one returns nil")
    func selection() async throws {
        let model = await model(existing: [["bundleID": "com.tinyspeck.slackmacgap"]])
        model.query = "s"
        let safari = try #require(model.results.first { $0.name == "Safari" })
        #expect(model.select(safari) == ["bundleID": "com.apple.Safari", "name": "Safari"])
        let slack = try #require(model.results.first { $0.name == "Slack" })
        #expect(model.select(slack) == nil)
    }

    @Test("keyboard: the first addable result is highlighted, arrows move within bounds, Return confirms")
    func keyboardNavigation() async {
        let model = await model(existing: [["bundleID": "com.apple.Safari"]])
        model.query = "s"   // Safari (added), Screenshot, Slack, zoom.us
        #expect(model.highlightedIndex == 1)
        model.moveHighlight(by: 1)
        #expect(model.highlightedIndex == 2)
        model.moveHighlight(by: 5)
        #expect(model.highlightedIndex == 3)
        model.moveHighlight(by: -10)
        #expect(model.highlightedIndex == 0)
        #expect(model.confirmHighlighted() == nil)   // Safari is already added
        model.moveHighlight(by: 2)
        #expect(model.confirmHighlighted() == ["bundleID": "com.tinyspeck.slackmacgap", "name": "Slack"])
        model.query = "face"
        #expect(model.highlightedIndex == 0)
        model.query = "zzz"
        #expect(model.highlightedIndex == nil)
        #expect(model.confirmHighlighted() == nil)
        model.moveHighlight(by: 1)
        #expect(model.highlightedIndex == nil)
    }

    @Test("empty state: loading, nothing installed, no matches; none while there are results")
    func emptyState() async {
        let empty = await model(apps: [])
        #expect(empty.emptyStateText == "No applications found. Use Choose… to pick one.")
        let model = await model()
        #expect(model.emptyStateText == nil)
        model.query = "  zzz "
        #expect(model.emptyStateText == "No applications match “zzz”. Use Choose… to pick one from a folder.")
        let loading = ApplicationPickerModel(catalog: catalog(), existing: [])
        loading.isLoading = true
        #expect(loading.emptyStateText == "Looking for applications…")
    }

    @Test("bundle → object: identifier and display name; missing identifier and non-bundles are errors")
    func bundleConversion() throws {
        let (root, url) = try makeBundle(named: "Editor", info: [
            "CFBundleIdentifier": "com.example.editor", "CFBundleName": "Editor Pro",
        ])
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(try ApplicationPickerModel.object(bundleURL: url) == ["bundleID": "com.example.editor",
                                                                      "name": "Editor Pro"])

        let (root2, noID) = try makeBundle(named: "Nameless", info: ["CFBundleName": "Nameless"])
        defer { try? FileManager.default.removeItem(at: root2) }
        #expect(throws: ApplicationPickerError.missingIdentifier(name: "Nameless")) {
            try ApplicationPickerModel.object(bundleURL: noID)
        }

        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("Missing-\(UUID()).app")
        #expect(throws: ApplicationPickerError.notAnApplication) {
            try ApplicationPickerModel.object(bundleURL: missing)
        }
    }

    @Test("a picked bundle sets a visible message when it has no identifier or is already added")
    func pickedBundleMessages() async throws {
        let (root, noID) = try makeBundle(named: "Nameless", info: ["CFBundleName": "Nameless"])
        defer { try? FileManager.default.removeItem(at: root) }
        let (root2, editor) = try makeBundle(named: "Editor", info: ["CFBundleIdentifier": "com.example.editor"])
        defer { try? FileManager.default.removeItem(at: root2) }

        let model = await model(existing: [["bundleID": "COM.example.EDITOR", "name": "Editor"]])
        #expect(model.pick(bundleURL: noID) == nil)
        #expect(model.errorMessage == "“Nameless” has no bundle identifier, so ControlApp cannot recognize it. "
            + "Choose another application.")
        #expect(model.pick(bundleURL: editor) == nil)
        #expect(model.errorMessage == "“Editor” is already in the list.")

        let fresh = await self.model()
        #expect(fresh.pick(bundleURL: editor) == ["bundleID": "com.example.editor", "name": "Editor"])
        #expect(fresh.errorMessage == nil)
    }

    @Test("no bundle IDs in any text the picker shows")
    func noBundleIDsVisible() async throws {
        let model = await model(existing: [["bundleID": "com.tinyspeck.slackmacgap"]])
        var strings: [String] = []
        for query in ["", "s", "zzz"] {
            model.query = query
            strings += model.results.flatMap { [$0.name, $0.folder] }
            strings += [model.emptyStateText].compactMap { $0 }
        }
        let (root, editor) = try makeBundle(named: "Editor", info: ["CFBundleIdentifier": "com.example.editor"])
        defer { try? FileManager.default.removeItem(at: root) }
        _ = model.pick(bundleURL: editor)
        let duplicate = ApplicationPickerModel(catalog: catalog(), existing: [["bundleID": "com.example.editor"]])
        _ = duplicate.pick(bundleURL: editor)
        strings += [model.errorMessage, duplicate.errorMessage].compactMap { $0 }
        strings += [ApplicationPickerError.notAnApplication.message,
                    ApplicationPickerError.missingIdentifier(name: "X").message]
        BundleIDVisibility.assertNone(in: strings,
                                      fixtures: BundleIDVisibility.commonFixtures + ["com.example.editor",
                                                                                     "com.apple.screenshot.launcher"])
    }
}
