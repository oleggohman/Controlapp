import Testing
@testable import ControlAppKit

@Suite("1.0.0 application summaries")
struct LegacyApplicationSummaryTests {
    @Test("real bundle IDs count as bundle IDs")
    func bundleIDs() {
        for id in ["com.apple.Safari", "us.zoom.xos", "notion.id", "com.tinyspeck.slackmacgap", "com.apple.mail",
                   "com.apple.FaceTime", "com.1password.1password", "com.microsoft.teams2"] {
            #expect(LegacyApplicationSummary.isBundleID(id[...]), "\(id)")
        }
    }

    @Test("app file names, versions and capitalised names are not bundle IDs")
    func notBundleIDs() {
        for token in ["Safari.app", "Xcode.app", "safari.app", "v1.2", "1.2", "Zoom.us", "Teams.app", "Safari", "",
                      "com.", ".com"] {
            #expect(!LegacyApplicationSummary.isBundleID(token[...]), "\(token)")
        }
    }

    @Test("1.0.0 summaries naming bundle IDs are recognised")
    func generatedSummaries() {
        #expect(LegacyApplicationSummary.isRuleSummary("us.zoom.xos is running"))
        #expect(LegacyApplicationSummary.isRuleSummary("com.apple.Safari is the active application"))
        #expect(LegacyApplicationSummary.isRuleSummary("Microphone in use by us.zoom.xos, com.apple.FaceTime"))
        #expect(LegacyApplicationSummary.isActionSummary("Open com.apple.mail"))
        #expect(LegacyApplicationSummary.isActionSummary("Quit notion.id"))
    }

    @Test("text the user typed with app file names or versions is kept")
    func userText() {
        #expect(!LegacyApplicationSummary.isActionSummary("Open Safari.app"))
        #expect(!LegacyApplicationSummary.isActionSummary("Quit Xcode.app"))
        #expect(!LegacyApplicationSummary.isActionSummary("Quit v1.2"))
        #expect(!LegacyApplicationSummary.isRuleSummary("Safari.app is running"))
        #expect(!LegacyApplicationSummary.isRuleSummary("Microphone in use by Zoom.us, Teams.app"))
        #expect(!LegacyApplicationSummary.isRuleSummary("Microphone in use by us.zoom.xos, Teams.app"))
    }
}
