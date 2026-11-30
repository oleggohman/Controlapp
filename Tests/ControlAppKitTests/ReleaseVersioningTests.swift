import Foundation
import Testing
@testable import ControlAppKit

@Suite("Release versioning")
struct ReleaseVersioningTests {
    /// Builds an appcast with one item per (build, short version) pair, versions as `<item>` child elements
    /// (the shape `generate_appcast` emits).
    private func appcast(_ items: [(build: String, short: String)]) -> Data {
        let body = items.map { item in
            """
            <item>
              <title>\(item.short)</title>
              <sparkle:version>\(item.build)</sparkle:version>
              <sparkle:shortVersionString>\(item.short)</sparkle:shortVersionString>
              <enclosure url="https://example.com/ControlApp-\(item.short).zip" length="10" type="application/octet-stream" sparkle:edSignature="abc"/>
            </item>
            """
        }.joined(separator: "\n")
        return feed(body)
    }

    private func feed(_ body: String) -> Data {
        Data("""
        <?xml version="1.0" encoding="utf-8"?>
        <rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
          <channel>
            <title>ControlApp</title>
            \(body)
          </channel>
        </rss>
        """.utf8)
    }

    // MARK: - Semantic versions

    @Test("Valid X.Y.Z versions parse", arguments: ["0.0.1", "1.0.0", "1.10.0", "12.3.45"])
    func validVersion(string: String) throws {
        let version = try #require(SemanticVersion(string))
        #expect(version.description == string)
    }

    @Test("Malformed versions are rejected", arguments: [
        "", "1", "1.0", "1.0.0.0", "v1.0.0", "1.0.0-beta", "-1.0.0", "1.-1.0", "1..0", " 1.0.0", "1.0.0 ", "a.b.c", "1.0.x",
        "01.0.0",
    ])
    func malformedVersion(string: String) {
        #expect(SemanticVersion(string) == nil)
        #expect(throws: ReleaseVersioningError.malformedVersion(string)) {
            try ReleaseVersioning.nextBuild(appcast: nil, requestedVersion: string)
        }
    }

    @Test("Versions compare numerically per component")
    func numericComparison() throws {
        #expect(try #require(SemanticVersion("1.9.0")) < #require(SemanticVersion("1.10.0")))
        #expect(try #require(SemanticVersion("1.0.9")) < #require(SemanticVersion("1.1.0")))
        #expect(try #require(SemanticVersion("0.9.9")) < #require(SemanticVersion("1.0.0")))
    }

    // MARK: - Appcast parsing

    @Test("Parses sparkle:version and shortVersionString from item child elements")
    func parsesChildElements() throws {
        let items = try ReleaseVersioning.parseAppcast(appcast([("1", "1.0.0"), ("2", "1.0.1")]))
        #expect(items == [
            AppcastItem(build: 1, shortVersion: SemanticVersion("1.0.0")),
            AppcastItem(build: 2, shortVersion: SemanticVersion("1.0.1")),
        ])
    }

    @Test("Parses versions given as enclosure attributes")
    func parsesEnclosureAttributes() throws {
        let data = feed("""
        <item>
          <enclosure url="https://example.com/a.zip" sparkle:version="7" sparkle:shortVersionString="1.2.3" length="1"/>
        </item>
        """)
        #expect(try ReleaseVersioning.parseAppcast(data) == [AppcastItem(build: 7, shortVersion: SemanticVersion("1.2.3"))])
    }

    @Test("Delta enclosures neither add items nor override the item's versions")
    func ignoresDeltas() throws {
        let data = feed("""
        <item>
          <sparkle:version>3</sparkle:version>
          <sparkle:shortVersionString>1.0.2</sparkle:shortVersionString>
          <enclosure url="https://example.com/full.zip" length="1"/>
          <sparkle:deltas>
            <enclosure url="https://example.com/d1.delta" sparkle:version="99" sparkle:shortVersionString="9.9.9" sparkle:deltaFrom="1"/>
            <enclosure url="https://example.com/d2.delta" sparkle:version="98" sparkle:deltaFrom="2"/>
          </sparkle:deltas>
        </item>
        """)
        #expect(try ReleaseVersioning.parseAppcast(data) == [AppcastItem(build: 3, shortVersion: SemanticVersion("1.0.2"))])
    }

    @Test("Empty input and a feed without items parse to no items", arguments: ["", "  \n\t ", nil])
    func emptyInput(text: String?) throws {
        let data = text.map { Data($0.utf8) } ?? Data()
        #expect(try ReleaseVersioning.parseAppcast(data).isEmpty)
    }

    @Test("A valid RSS feed with zero items parses to no items")
    func feedWithoutItems() throws {
        #expect(try ReleaseVersioning.parseAppcast(feed("")).isEmpty)
    }

    @Test("Malformed XML throws instead of looking like an empty feed")
    func malformedXML() {
        #expect(throws: ReleaseVersioningError.self) {
            try ReleaseVersioning.parseAppcast(Data("<rss><channel><item></channel>".utf8))
        }
        #expect(throws: ReleaseVersioningError.self) {
            try ReleaseVersioning.parseAppcast(Data("not xml at all".utf8))
        }
    }

    @Test("Well-formed XML that is not an RSS feed throws instead of looking like an empty feed", arguments: [
        "<html><body>Not Found</body></html>",
        "<feed xmlns=\"http://www.w3.org/2005/Atom\"><title>Releases</title></feed>",
        "<plist version=\"1.0\"><dict/></plist>",
    ])
    func notAnRSSFeed(text: String) {
        #expect(throws: ReleaseVersioningError.self) {
            try ReleaseVersioning.parseAppcast(Data(text.utf8))
        }
        #expect(throws: ReleaseVersioningError.self) {
            try ReleaseVersioning.nextBuild(appcast: Data(text.utf8), requestedVersion: "1.0.0")
        }
    }

    @Test("An item without sparkle:shortVersionString throws")
    func missingShortVersion() {
        let data = feed("<item><sparkle:version>7</sparkle:version></item>")
        #expect(throws: ReleaseVersioningError.malformedAppcast("an item has no sparkle:shortVersionString")) {
            try ReleaseVersioning.parseAppcast(data)
        }
        #expect(throws: ReleaseVersioningError.self) {
            try ReleaseVersioning.nextBuild(appcast: data, requestedVersion: "1.0.0")
        }
    }

    @Test("An item without sparkle:version throws")
    func missingBuild() {
        let data = feed("<item><sparkle:shortVersionString>1.0.0</sparkle:shortVersionString></item>")
        #expect(throws: ReleaseVersioningError.missingBuild) {
            try ReleaseVersioning.parseAppcast(data)
        }
    }

    @Test("A non-integer sparkle:version throws", arguments: ["1.0", "abc", "-1", "0", ""])
    func malformedBuild(build: String) {
        #expect(throws: ReleaseVersioningError.malformedBuild(build)) {
            try ReleaseVersioning.parseAppcast(appcast([(build, "1.0.0")]))
        }
    }

    @Test("A malformed shortVersionString in the feed throws")
    func malformedFeedVersion() {
        #expect(throws: ReleaseVersioningError.malformedVersion("1.0")) {
            try ReleaseVersioning.parseAppcast(appcast([("1", "1.0")]))
        }
    }

    // MARK: - Next build

    @Test("Next build is 1 for a missing, empty or item-less feed")
    func firstBuild() throws {
        #expect(try ReleaseVersioning.nextBuild(appcast: nil, requestedVersion: "1.0.0") == 1)
        #expect(try ReleaseVersioning.nextBuild(appcast: Data(), requestedVersion: "1.0.0") == 1)
        #expect(try ReleaseVersioning.nextBuild(appcast: Data(" \n".utf8), requestedVersion: "1.0.0") == 1)
        #expect(try ReleaseVersioning.nextBuild(appcast: feed(""), requestedVersion: "1.0.0") == 1)
    }

    @Test("Next build is the highest published build plus one, compared numerically")
    func maxPlusOne() throws {
        let data = appcast([("10", "1.0.9"), ("9", "1.0.8"), ("2", "1.0.1")])
        #expect(try ReleaseVersioning.nextBuild(appcast: data, requestedVersion: "1.1.0") == 11)
    }

    @Test("Requested version must be newer than the latest published one, not just the first or highest-build item")
    func latestAcrossItems() throws {
        // Feed order and build order deliberately disagree with version order.
        let data = appcast([("5", "1.2.0"), ("7", "1.10.0"), ("6", "1.9.0")])
        #expect(throws: ReleaseVersioningError.versionNotNewer(requested: "1.9.5", latest: "1.10.0")) {
            try ReleaseVersioning.nextBuild(appcast: data, requestedVersion: "1.9.5")
        }
        #expect(try ReleaseVersioning.nextBuild(appcast: data, requestedVersion: "1.10.1") == 8)
    }

    @Test("Requested version equal to or older than the latest is rejected", arguments: ["1.0.1", "1.0.0", "0.9.0"])
    func notNewer(requested: String) {
        let data = appcast([("1", "1.0.0"), ("2", "1.0.1")])
        #expect(throws: ReleaseVersioningError.versionNotNewer(requested: requested, latest: "1.0.1")) {
            try ReleaseVersioning.nextBuild(appcast: data, requestedVersion: requested)
        }
    }

    @Test("Malformed feed propagates through nextBuild")
    func nextBuildMalformedFeed() {
        #expect(throws: ReleaseVersioningError.self) {
            try ReleaseVersioning.nextBuild(appcast: Data("<rss>".utf8), requestedVersion: "1.0.0")
        }
    }
}
