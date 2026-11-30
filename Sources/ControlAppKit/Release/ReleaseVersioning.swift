import Foundation

/// A strict `X.Y.Z` marketing version (CFBundleShortVersionString): three non-negative integers,
/// no prefix, suffix or leading zeros.
public struct SemanticVersion: Comparable, Hashable, Sendable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int

    public init?(_ string: String) {
        let parts = string.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        var numbers: [Int] = []
        for part in parts {
            guard !part.isEmpty, part.allSatisfy({ $0.isASCII && $0.isNumber }),
                  part == "0" || part.first != "0",
                  let number = Int(part) else { return nil }
            numbers.append(number)
        }
        major = numbers[0]
        minor = numbers[1]
        patch = numbers[2]
    }

    public var description: String { "\(major).\(minor).\(patch)" }

    public static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
    }
}

/// One published release in the appcast: `sparkle:version` (CFBundleVersion) and
/// `sparkle:shortVersionString` (CFBundleShortVersionString; never nil in a parsed feed).
public struct AppcastItem: Equatable, Sendable {
    public let build: Int
    public let shortVersion: SemanticVersion?

    public init(build: Int, shortVersion: SemanticVersion?) {
        self.build = build
        self.shortVersion = shortVersion
    }
}

public enum ReleaseVersioningError: Error, Equatable, CustomStringConvertible {
    case malformedVersion(String)
    case versionNotNewer(requested: String, latest: String)
    case malformedAppcast(String)
    case missingBuild
    case malformedBuild(String)

    public var description: String {
        switch self {
        case .malformedVersion(let version):
            "malformed version '\(version)' (expected X.Y.Z)"
        case .versionNotNewer(let requested, let latest):
            "version \(requested) is not newer than the latest published version \(latest)"
        case .malformedAppcast(let reason):
            "malformed appcast: \(reason)"
        case .missingBuild:
            "malformed appcast: an item has no sparkle:version"
        case .malformedBuild(let build):
            "malformed appcast: sparkle:version '\(build)' is not a positive integer"
        }
    }
}

/// Pure release-numbering rules (no git, no network): the caller supplies the published appcast.
public enum ReleaseVersioning {
    /// CFBundleVersion for a new release `requestedVersion`: highest published build + 1 (1 for an empty feed).
    /// Throws if `requestedVersion` is malformed or not newer than every published version.
    /// `nil`, empty or whitespace-only `appcast` data means nothing has been published yet.
    public static func nextBuild(appcast: Data?, requestedVersion: String) throws -> Int {
        guard let requested = SemanticVersion(requestedVersion) else {
            throw ReleaseVersioningError.malformedVersion(requestedVersion)
        }
        let items = try parseAppcast(appcast ?? Data())
        if let latest = items.compactMap(\.shortVersion).max(), requested <= latest {
            throw ReleaseVersioningError.versionNotNewer(requested: requestedVersion, latest: latest.description)
        }
        return (items.map(\.build).max() ?? 0) + 1
    }

    /// Parses the `<item>`s of a Sparkle appcast. Versions are read from the item's child elements, falling back
    /// to its top-level `<enclosure>` attributes; delta enclosures are ignored. Empty input yields no items;
    /// anything else that is not well-formed, has another root element than `<rss>` (an HTML error page, say)
    /// or holds an item without either version throws.
    public static func parseAppcast(_ data: Data) throws -> [AppcastItem] {
        if data.allSatisfy({ [0x20, 0x09, 0x0A, 0x0D].contains($0) }) { return [] }
        let delegate = AppcastParserDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        let ok = parser.parse()
        if let error = delegate.error { throw error }
        guard ok else {
            throw ReleaseVersioningError.malformedAppcast(parser.parserError?.localizedDescription ?? "unknown error")
        }
        return delegate.items
    }

    fileprivate static func parseBuild(_ string: String) throws -> Int {
        guard !string.isEmpty, string.allSatisfy({ $0.isASCII && $0.isNumber }),
              let build = Int(string), build > 0 else {
            throw ReleaseVersioningError.malformedBuild(string)
        }
        return build
    }
}

/// Collects raw version strings per `<item>`, tracking the element path so nested delta enclosures are skipped.
private final class AppcastParserDelegate: NSObject, XMLParserDelegate {
    private static let versionKey = "sparkle:version"
    private static let shortVersionKey = "sparkle:shortVersionString"

    private struct PendingItem {
        var version: String?
        var shortVersion: String?
        var enclosureVersion: String?
        var enclosureShortVersion: String?
    }

    var items: [AppcastItem] = []
    var error: ReleaseVersioningError?

    private var path: [String] = []
    private var pending: PendingItem?
    private var text = ""

    /// True when the current element is a direct child of an `<item>`.
    private var isDirectChildOfItem: Bool { path.count >= 2 && path[path.count - 2] == "item" }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String] = [:]) {
        if path.isEmpty, elementName != "rss" {
            error = .malformedAppcast("root element is <\(elementName)>, expected <rss>")
            parser.abortParsing()
            return
        }
        path.append(elementName)
        text = ""
        if elementName == "item" {
            pending = PendingItem()
        } else if elementName == "enclosure", isDirectChildOfItem {
            pending?.enclosureVersion = attributes[Self.versionKey]
            pending?.enclosureShortVersion = attributes[Self.shortVersionKey]
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                qualifiedName: String?) {
        guard !path.isEmpty else { return }
        defer { path.removeLast() }
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        text = ""
        if elementName == Self.versionKey, isDirectChildOfItem {
            pending?.version = value
        } else if elementName == Self.shortVersionKey, isDirectChildOfItem {
            pending?.shortVersion = value
        } else if elementName == "item", let item = pending {
            pending = nil
            do {
                items.append(try makeItem(item))
            } catch let failure as ReleaseVersioningError {
                error = failure
                parser.abortParsing()
            } catch {}
        }
    }

    private func makeItem(_ item: PendingItem) throws -> AppcastItem {
        guard let rawBuild = item.version ?? item.enclosureVersion else {
            throw ReleaseVersioningError.missingBuild
        }
        let build = try ReleaseVersioning.parseBuild(rawBuild)
        // Without it the "not newer than the latest published version" check would skip this item.
        guard let rawShort = item.shortVersion ?? item.enclosureShortVersion else {
            throw ReleaseVersioningError.malformedAppcast("an item has no sparkle:shortVersionString")
        }
        guard let shortVersion = SemanticVersion(rawShort) else {
            throw ReleaseVersioningError.malformedVersion(rawShort)
        }
        return AppcastItem(build: build, shortVersion: shortVersion)
    }
}
