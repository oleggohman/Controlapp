import Foundation
import Testing
@testable import ControlAppKit

// MARK: - Bundle-ID list parsing

@Suite struct MicrophoneRuleParsingTests {
    @Test func splitsOnCommasWhitespaceAndNewlines() {
        let ids = MicrophoneRule.bundleIDs(from: "us.zoom.xos, com.tinyspeck.slackmacgap\ncom.microsoft.teams2\tcom.apple.FaceTime")
        #expect(ids == ["us.zoom.xos", "com.tinyspeck.slackmacgap", "com.microsoft.teams2", "com.apple.FaceTime"])
    }

    @Test func trimsAndDropsEmptyEntries() {
        #expect(MicrophoneRule.bundleIDs(from: " ,, us.zoom.xos ,  ,") == ["us.zoom.xos"])
    }

    @Test func dedupsCaseInsensitivelyKeepingFirstCasing() {
        #expect(MicrophoneRule.bundleIDs(from: "com.apple.FaceTime, com.apple.facetime, US.ZOOM.XOS, us.zoom.xos")
            == ["com.apple.FaceTime", "US.ZOOM.XOS"])
    }

    @Test func emptyInputGivesEmptyList() {
        #expect(MicrophoneRule.bundleIDs(from: nil) == [])
        #expect(MicrophoneRule.bundleIDs(from: "") == [])
        #expect(MicrophoneRule.bundleIDs(from: " , \n ,") == [])
    }
}

// MARK: - Process ownership

@Suite struct AppRuleOwnsTests {
    @Test func exactMatch() {
        #expect(AppRule.owns(processBundleID: "us.zoom.xos", appBundleID: "us.zoom.xos"))
    }

    @Test func caseInsensitiveAndTrimmed() {
        #expect(AppRule.owns(processBundleID: "COM.Apple.FaceTime", appBundleID: " com.apple.facetime "))
    }

    @Test func helperProcessesMatchByDottedPrefix() {
        #expect(AppRule.owns(processBundleID: "com.tinyspeck.slackmacgap.helper", appBundleID: "com.tinyspeck.slackmacgap"))
        #expect(AppRule.owns(processBundleID: "com.microsoft.teams2.modulehost", appBundleID: "com.microsoft.teams2"))
    }

    @Test func prefixWithoutDotDoesNotMatch() {
        #expect(!AppRule.owns(processBundleID: "us.zoom.xosfoo", appBundleID: "us.zoom.xos"))
    }

    @Test func emptyIDsNeverMatch() {
        #expect(!AppRule.owns(processBundleID: "", appBundleID: "us.zoom.xos"))
        #expect(!AppRule.owns(processBundleID: "   ", appBundleID: "us.zoom.xos"))
        #expect(!AppRule.owns(processBundleID: "us.zoom.xos", appBundleID: ""))
    }

    @Test func unrelatedIDsDoNotMatch() {
        #expect(!AppRule.owns(processBundleID: "com.apple.Music", appBundleID: "us.zoom.xos"))
    }
}

@Suite struct MicrophoneIdentifiersTests {
    @Test func identifiers() {
        #expect(SourceID.microphone.rawValue == "microphone")
        #expect(RuleType.microphoneInUse.rawValue == "microphoneInUse")
    }
}
