import ControlAppKit
import Testing

@Suite("Bundle-ID visibility audit helper")
struct BundleIDVisibilityTests {
    @Test("finds fixtures in any letter case and reports each pair")
    func violations() {
        let found = BundleIDVisibility.violations(
            in: ["Open us.zoom.xos", "Quit COM.APPLE.SAFARI and us.zoom.xos", "Open Zoom"],
            fixtures: ["us.zoom.xos", "com.apple.Safari", " "])
        #expect(found == [
            .init(bundleID: "us.zoom.xos", text: "Open us.zoom.xos"),
            .init(bundleID: "us.zoom.xos", text: "Quit COM.APPLE.SAFARI and us.zoom.xos"),
            .init(bundleID: "com.apple.Safari", text: "Quit COM.APPLE.SAFARI and us.zoom.xos"),
        ])
    }

    @Test("passes when no fixture appears")
    func clean() {
        BundleIDVisibility.assertNone(in: ["Open Zoom", "Microphone in use by Slack", ""])
        BundleIDVisibility.assertNone(in: [], fixtures: ["us.zoom.xos"])
    }

    @Test("records an issue per visible bundle ID")
    func fails() {
        withKnownIssue {
            BundleIDVisibility.assertNone(in: ["Could not open us.zoom.xos"])
        }
        withKnownIssue {
            BundleIDVisibility.assertNone(in: ["Safari (com.apple.safari)"], fixtures: ["com.apple.Safari"])
        }
    }

    @Test("empty fixtures are an issue, never a vacuous pass")
    func emptyFixtures() {
        withKnownIssue {
            BundleIDVisibility.assertNone(in: ["anything"], fixtures: [])
        }
        withKnownIssue {
            BundleIDVisibility.assertNone(in: ["anything"], fixtures: ["  "])
        }
    }

    @Test("the common fixtures cover the video-call preset")
    func commonFixtures() {
        let preset = MicrophoneSource.videoCallPresetObjects.compactMap { $0["bundleID"] }
        #expect(Set(preset).isSubset(of: Set(BundleIDVisibility.commonFixtures)))
    }
}
