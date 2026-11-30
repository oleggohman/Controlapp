import Foundation
import Observation

/// Why a bundle picked in the file panel cannot be added.
public enum ApplicationPickerError: Error, Equatable, Sendable {
    /// The file is not a readable application bundle.
    case notAnApplication
    /// The bundle has no `CFBundleIdentifier`, so rules and actions could not refer to it.
    case missingIdentifier(name: String)

    /// Text shown in the picker (never a bundle ID).
    public var message: String {
        switch self {
        case .notAnApplication:
            "This file is not an application. Choose an app."
        case .missingIdentifier(let name):
            "“\(name)” has no bundle identifier, so ControlApp cannot recognize it. Choose another application."
        }
    }
}

/// One search result of the application picker.
public struct ApplicationPickerRow: Identifiable, Hashable, Sendable {
    public var application: InstalledApplication
    /// Already in the list being edited (shown as added; selecting it does nothing).
    public var isAdded: Bool

    /// Lowercased bundle ID; identity only, never shown.
    public var id: String { application.bundleID.lowercased() }
    public var name: String { application.name }
    /// Folder holding the app, e.g. "Applications" or "Utilities".
    public var folder: String { application.url.deletingLastPathComponent().lastPathComponent }
    public var url: URL { application.url }
}

/// State of the "Add application" picker: a name search over the application catalog with keyboard highlight,
/// already-added detection and conversion of a picked `.app` bundle into a row object `{bundleID, name}`.
///
/// Independent of rules and actions: the caller passes the rows it already has (`existing`) and inserts the
/// returned object itself.
@MainActor
@Observable
public final class ApplicationPickerModel {
    /// Search text; changing it moves the highlight to the first addable result.
    public var query = "" {
        didSet { resetHighlight() }
    }
    /// Rows already in the edited list (`bundleID` key); their apps are shown as added.
    public var existing: [[String: String]] {
        didSet { resetHighlight() }
    }
    /// Index into `results` of the keyboard-highlighted row.
    public private(set) var highlightedIndex: Int?
    /// True while the catalog rescans.
    public var isLoading = false
    /// Message for the last picked bundle that could not be added.
    public var errorMessage: String?

    @ObservationIgnored private let catalog: ApplicationCatalog

    public init(catalog: ApplicationCatalog, existing: [[String: String]] = []) {
        self.catalog = catalog
        self.existing = existing
        resetHighlight()
    }

    /// Apps whose name matches `query`, ranked by the index.
    public var results: [ApplicationPickerRow] {
        catalog.index.search(query).map { ApplicationPickerRow(application: $0, isAdded: isAdded(bundleID: $0.bundleID)) }
    }

    /// Text shown instead of the results when there are none; nil when there are results.
    public var emptyStateText: String? {
        guard results.isEmpty else { return nil }
        if isLoading { return "Looking for applications…" }
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if catalog.index.apps.isEmpty || needle.isEmpty {
            return "No applications found. Use Choose… to pick one."
        }
        return "No applications match “\(needle)”. Use Choose… to pick one from a folder."
    }

    /// Rescans the installed applications (call when the picker opens).
    public func refresh() async {
        isLoading = true
        await catalog.refresh()
        isLoading = false
        resetHighlight()
    }

    /// Whether a row of `existing` holds `bundleID` (case-insensitive, trimmed).
    public func isAdded(bundleID: String) -> Bool {
        let key = Self.key(bundleID)
        guard !key.isEmpty else { return false }
        return existing.contains { Self.key($0[MicrophoneRule.bundleIDKey] ?? "") == key }
    }

    /// Moves the highlight by `offset` rows, staying within the results.
    public func moveHighlight(by offset: Int) {
        let count = results.count
        guard count > 0 else {
            highlightedIndex = nil
            return
        }
        let current = highlightedIndex ?? (offset > 0 ? -1 : count)
        highlightedIndex = min(max(current + offset, 0), count - 1)
    }

    /// Highlights the row at `index` (e.g. on hover); out-of-range indexes are ignored.
    public func highlight(_ index: Int) {
        guard results.indices.contains(index) else { return }
        highlightedIndex = index
    }

    /// The object for the highlighted row (Return), or nil when nothing addable is highlighted.
    public func confirmHighlighted() -> [String: String]? {
        let rows = results
        guard let index = highlightedIndex, rows.indices.contains(index) else { return nil }
        return select(rows[index])
    }

    /// The row object `{bundleID, name}` for `row`, or nil when the app is already added.
    public func select(_ row: ApplicationPickerRow) -> [String: String]? {
        guard !isAdded(bundleID: row.application.bundleID) else { return nil }
        errorMessage = nil
        return Self.object(for: row.application)
    }

    /// The object for a bundle chosen in the file panel, or nil with `errorMessage` set when it cannot be read,
    /// has no bundle identifier, or is already added.
    public func pick(bundleURL: URL) -> [String: String]? {
        do {
            let object = try Self.object(bundleURL: bundleURL)
            if isAdded(bundleID: object[MicrophoneRule.bundleIDKey] ?? "") {
                errorMessage = "“\(object[MicrophoneRule.nameKey] ?? "")” is already in the list."
                return nil
            }
            errorMessage = nil
            return object
        } catch {
            errorMessage = error.message
            return nil
        }
    }

    /// Reads the bundle at `bundleURL` into `{bundleID, name}`.
    public static func object(bundleURL: URL) throws(ApplicationPickerError) -> [String: String] {
        guard FileManager.default.fileExists(atPath: bundleURL.path), Bundle(url: bundleURL) != nil else {
            throw .notAnApplication
        }
        guard let app = InstalledApplication(bundleURL: bundleURL) else {
            throw .missingIdentifier(name: displayName(ofBundleAt: bundleURL))
        }
        return object(for: app)
    }

    private static func object(for app: InstalledApplication) -> [String: String] {
        [MicrophoneRule.bundleIDKey: app.bundleID, MicrophoneRule.nameKey: app.name]
    }

    /// Name of a bundle without an identifier: `CFBundleDisplayName`, `CFBundleName`, else the file name.
    private static func displayName(ofBundleAt url: URL) -> String {
        let bundle = Bundle(url: url)
        let candidates = ["CFBundleDisplayName", "CFBundleName"].map {
            (bundle?.object(forInfoDictionaryKey: $0) as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return candidates.compactMap { $0 }.first { !$0.isEmpty } ?? url.deletingPathExtension().lastPathComponent
    }

    /// Highlights the first result that is not added yet (nil when there is none).
    private func resetHighlight() {
        highlightedIndex = results.firstIndex { !$0.isAdded }
    }

    private static func key(_ bundleID: String) -> String {
        bundleID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
