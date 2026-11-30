import Foundation

/// An application bundle found on disk.
public struct InstalledApplication: Hashable, Sendable {
    public var bundleID: String
    /// Display name: `CFBundleDisplayName`, else `CFBundleName`, else the file name without `.app`.
    public var name: String
    /// Location of the `.app` bundle.
    public var url: URL

    public init(bundleID: String, name: String, url: URL) {
        self.bundleID = bundleID
        self.name = name
        self.url = url
    }
}

/// Searchable list of installed applications. Pure value; the catalog rebuilds it after each scan.
///
/// Apps are deduplicated by bundle ID, case-insensitively; the first occurrence wins (scan order puts
/// `/Applications` before the system folders). Apps without a bundle ID are dropped.
public struct ApplicationIndex: Sendable {
    public let apps: [InstalledApplication]
    private let byBundleID: [String: InstalledApplication]
    /// Folded name per app, parallel to `apps`.
    private let foldedNames: [String]

    public init(apps: [InstalledApplication]) {
        var seen: [String: InstalledApplication] = [:]
        var unique: [InstalledApplication] = []
        for app in apps {
            let key = Self.key(app.bundleID)
            guard !key.isEmpty, seen[key] == nil else { continue }
            seen[key] = app
            unique.append(app)
        }
        self.apps = unique
        self.byBundleID = seen
        self.foldedNames = unique.map { Self.fold($0.name) }
    }

    /// The app with `bundleID` (case-insensitive), if indexed.
    public func application(bundleID: String) -> InstalledApplication? {
        byBundleID[Self.key(bundleID)]
    }

    /// Apps whose NAME matches `query`, case- and diacritic-insensitively (bundle IDs are never searched).
    ///
    /// Ranking: the name starts with the query, then a word of the name starts with it, then the name contains it;
    /// within a rank by name, then bundle ID. A blank query lists every app by name.
    public func search(_ query: String) -> [InstalledApplication] {
        let needle = Self.fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
        let ranked: [(rank: Int, app: InstalledApplication)] = zip(foldedNames, apps).compactMap { name, app in
            guard let rank = Self.rank(name: name, needle: needle) else { return nil }
            return (rank, app)
        }
        return ranked.sorted { lhs, rhs in
            if lhs.rank != rhs.rank { return lhs.rank < rhs.rank }
            switch lhs.app.name.localizedStandardCompare(rhs.app.name) {
            case .orderedAscending: return true
            case .orderedDescending: return false
            case .orderedSame: return lhs.app.bundleID.lowercased() < rhs.app.bundleID.lowercased()
            }
        }.map(\.app)
    }

    /// 0 = prefix, 1 = word prefix, 2 = contains, nil = no match. An empty needle matches everything at rank 0.
    private static func rank(name: String, needle: String) -> Int? {
        if needle.isEmpty || name.hasPrefix(needle) { return 0 }
        let words = name.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        if words.contains(where: { $0.hasPrefix(needle) }) { return 1 }
        if name.contains(needle) { return 2 }
        return nil
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    private static func key(_ bundleID: String) -> String {
        bundleID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
