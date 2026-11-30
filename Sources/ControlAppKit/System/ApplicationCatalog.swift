import AppKit
import Foundation
import Observation

/// Lists the installed applications.
public protocol ApplicationEnumerating: Sendable {
    func applications() async -> [InstalledApplication]
}

/// Finds one application by bundle ID outside the index (e.g. an app installed in an unscanned folder).
public protocol ApplicationLookup: Sendable {
    func application(bundleID: String) -> InstalledApplication?
}

/// Scans application folders plus one subfolder level for `.app` bundles. Thin adapter.
///
/// Bundles nested in other bundles are not scanned; symlinked apps (like `/Applications/Safari.app`) are followed.
public struct FileSystemApplicationEnumerator: ApplicationEnumerating {
    /// `/Applications`, `/Applications/Utilities`, `/System/Applications`, `/System/Applications/Utilities`,
    /// `~/Applications`, in this order (the index keeps the first copy of a bundle ID).
    public static let standardRoots: [URL] = [
        URL(fileURLWithPath: "/Applications", isDirectory: true),
        URL(fileURLWithPath: "/Applications/Utilities", isDirectory: true),
        URL(fileURLWithPath: "/System/Applications", isDirectory: true),
        URL(fileURLWithPath: "/System/Applications/Utilities", isDirectory: true),
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true),
    ]

    public let roots: [URL]

    public init(roots: [URL] = FileSystemApplicationEnumerator.standardRoots) {
        self.roots = roots
    }

    /// Runs off the main actor: reading many bundles takes a while.
    @concurrent
    public func applications() async -> [InstalledApplication] {
        var result: [InstalledApplication] = []
        for root in roots {
            for item in Self.contents(of: root) {
                if Self.isApp(item) {
                    if let app = InstalledApplication(bundleURL: item) { result.append(app) }
                } else if Self.isDirectory(item) {
                    // One subfolder level, e.g. /Applications/Microsoft Office/…
                    for nested in Self.contents(of: item) where Self.isApp(nested) {
                        if let app = InstalledApplication(bundleURL: nested) { result.append(app) }
                    }
                }
            }
        }
        return result
    }

    /// Skips dot-files only: `.skipsHiddenFiles` would also drop items with the Finder "hidden" flag, which macOS
    /// sets on `/Applications/Safari.app`.
    private static func contents(of folder: URL) -> [URL] {
        let items = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: [])) ?? []
        return items.filter { !$0.lastPathComponent.hasPrefix(".") }
    }

    /// Decided by the extension first, so a symlinked app (not a directory itself) counts.
    private static func isApp(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == "app"
    }

    private static func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }
}

extension InstalledApplication {
    /// Reads the bundle at `bundleURL`; nil when it has no bundle identifier.
    init?(bundleURL: URL) {
        guard let bundle = Bundle(url: bundleURL),
              let bundleID = Self.nonBlank(bundle.bundleIdentifier)
        else { return nil }
        let name = Self.nonBlank(bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? Self.nonBlank(bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? bundleURL.deletingPathExtension().lastPathComponent
        self.init(bundleID: bundleID, name: name, url: bundleURL)
    }

    private static func nonBlank(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }
}

/// `ApplicationLookup` backed by `NSWorkspace.urlForApplication(withBundleIdentifier:)`. Thin adapter.
public struct WorkspaceApplicationLookup: ApplicationLookup {
    public init() {}

    public func application(bundleID: String) -> InstalledApplication? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        return InstalledApplication(bundleURL: url)
    }
}

/// Enumerator returning a fixed list (tests, previews, inert defaults).
public struct FixedApplicationEnumerator: ApplicationEnumerating {
    public var apps: [InstalledApplication]

    public init(_ apps: [InstalledApplication] = []) {
        self.apps = apps
    }

    public func applications() async -> [InstalledApplication] {
        apps
    }
}

/// Lookup answering from a fixed list (tests, previews, inert defaults).
public struct FixedApplicationLookup: ApplicationLookup {
    private let index: ApplicationIndex

    public init(_ apps: [InstalledApplication] = []) {
        index = ApplicationIndex(apps: apps)
    }

    public func application(bundleID: String) -> InstalledApplication? {
        index.application(bundleID: bundleID)
    }
}

/// Cached application index plus display-name resolution for stored bundle IDs.
///
/// The index is empty until `refresh()` (call it when a picker opens). Names resolve in this order: the index,
/// the workspace lookup, the name stored with the rule/action, then "Unknown application" — never the bundle ID.
@MainActor
@Observable
public final class ApplicationCatalog {
    public nonisolated static let unknownName = "Unknown application"

    public private(set) var index: ApplicationIndex

    @ObservationIgnored private let enumerator: any ApplicationEnumerating
    @ObservationIgnored private let lookup: any ApplicationLookup
    /// Lookup answers per lowercased bundle ID (nil = not found); cleared by `refresh()`.
    @ObservationIgnored private var lookupCache: [String: InstalledApplication?] = [:]

    /// `index` seeds the catalog before the first `refresh()` (previews and snapshots); empty by default.
    public init(enumerator: any ApplicationEnumerating, lookup: any ApplicationLookup,
                index: ApplicationIndex = ApplicationIndex(apps: [])) {
        self.enumerator = enumerator
        self.lookup = lookup
        self.index = index
    }

    /// Scans the real application folders and asks `NSWorkspace` for the rest.
    public static func live() -> ApplicationCatalog {
        ApplicationCatalog(enumerator: FileSystemApplicationEnumerator(), lookup: WorkspaceApplicationLookup())
    }

    /// A catalog that never finds anything (default for tests and previews).
    public static func empty() -> ApplicationCatalog {
        ApplicationCatalog(enumerator: FixedApplicationEnumerator(), lookup: FixedApplicationLookup())
    }

    /// Rescans the applications and forgets cached lookups.
    public func refresh() async {
        let apps = await enumerator.applications()
        index = ApplicationIndex(apps: apps)
        lookupCache = [:]
    }

    /// The app with `bundleID` from the index, else from the workspace lookup.
    public func application(bundleID: String) -> InstalledApplication? {
        index.application(bundleID: bundleID) ?? lookedUp(bundleID)
    }

    /// The name to show for an app stored as `bundleID` with the optional `storedName` captured when it was added.
    public func displayName(bundleID: String, storedName: String?) -> String {
        Self.nonBlank(index.application(bundleID: bundleID)?.name)
            ?? Self.nonBlank(lookedUp(bundleID)?.name)
            ?? Self.nonBlank(storedName)
            ?? Self.unknownName
    }

    /// `displayName(bundleID:storedName:)` as a resolver for handlers running off the main actor.
    public nonisolated var nameResolver: ApplicationNameResolver {
        { [self] bundleID, storedName in await displayName(bundleID: bundleID, storedName: storedName) }
    }

    /// Workspace lookup, cached per bundle ID (case-insensitive) including misses.
    private func lookedUp(_ bundleID: String) -> InstalledApplication? {
        let trimmed = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let key = trimmed.lowercased()
        if let cached = lookupCache[key] { return cached }
        let found = lookup.application(bundleID: trimmed)
        lookupCache[key] = found
        return found
    }

    private static func nonBlank(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }
}
