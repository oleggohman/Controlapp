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

// MARK: - Fakes

/// Returns canned capturing bundle IDs; `capturing == nil` simulates a failed HAL query.
final class FakeMicrophoneProbe: MicrophoneProbe, @unchecked Sendable {
    private let lock = NSLock()
    private var _capturing: [String]?

    init(capturing: [String]? = []) {
        _capturing = capturing
    }

    var capturing: [String]? {
        get { lock.withLock { _capturing } }
        set { lock.withLock { _capturing = newValue } }
    }

    func capturingBundleIDs() async -> [String]? {
        lock.withLock { _capturing }
    }
}

/// Counts how often the running applications are read.
private final class CountingWorkspaceProbe: WorkspaceProbe, @unchecked Sendable {
    private let lock = NSLock()
    private let running: [RunningApp]
    private var _calls = 0

    init(running: [RunningApp]) {
        self.running = running
    }

    var calls: Int { lock.withLock { _calls } }

    func runningApplications() async -> [RunningApp] {
        lock.withLock {
            _calls += 1
            return running
        }
    }

    func frontmostApplication() async -> RunningApp? { nil }
}

private let zoomID = "us.zoom.xos"
private let slackID = "com.tinyspeck.slackmacgap"

/// A rule with one `bundleID` object per comma-separated entry (untrimmed); `nil` gives one empty object.
private func micRule(_ bundleIDs: String?, type: RuleType = .microphoneInUse) -> Rule {
    let objects = bundleIDs.map { $0.components(separatedBy: ",").map { ["bundleID": $0] } } ?? [[:]]
    return Rule(type: type, objects: objects, contextID: UUID())
}

// MARK: - Microphone source

@Suite("Microphone source")
@MainActor
struct MicrophoneSourceTests {
    private func source(capturing: [String]?, running: [RunningApp] = [])
        async -> (MicrophoneSource, FakeMicrophoneProbe, CountingWorkspaceProbe) {
        let probe = FakeMicrophoneProbe(capturing: capturing)
        let workspace = CountingWorkspaceProbe(running: running)
        let source = MicrophoneSource(probe: probe, workspaceProbe: workspace)
        await source.refresh()
        return (source, probe, workspace)
    }

    private func freshSource() -> MicrophoneSource {
        MicrophoneSource(probe: FakeMicrophoneProbe(), workspaceProbe: CountingWorkspaceProbe(running: []))
    }

    @Test func identity() {
        let source = freshSource()
        #expect(source.id == .microphone)
        #expect(source.name == "Microphone")
        #expect(source.ruleTypes == [.microphoneInUse])
    }

    // MARK: Status

    @Test func noDataBeforeRefresh() {
        let source = freshSource()
        #expect(source.status == .noData)
        #expect(source.matches(micRule(zoomID)) == nil)
    }

    @Test func noDataWhenProbeFails() async {
        let (source, _, _) = await source(capturing: nil)
        #expect(source.status == .noData)
        #expect(source.matches(micRule(zoomID)) == nil)
    }

    @Test func okWithEmptyList() async {
        let (source, _, _) = await source(capturing: [])
        #expect(source.status == .ok)
    }

    // MARK: Matching

    @Test func helperProcessMatchesListedApp() async {
        let (source, _, _) = await source(capturing: ["com.tinyspeck.slackmacgap.helper"])
        #expect(source.matches(micRule("\(zoomID), \(slackID)")) == true)
    }

    /// Acceptance: a rule listing the three meeting apps matches a Teams helper capture and nothing else.
    @Test func meetingAppsRuleMatchesTeamsHelperOnly() async {
        let meetingApps = "us.zoom.xos, com.tinyspeck.slackmacgap, com.microsoft.teams2"
        let (teams, _, _) = await source(capturing: ["com.microsoft.teams2.helper"])
        #expect(teams.matches(micRule(meetingApps)) == true)
        let (other, _, _) = await source(capturing: ["com.apple.VoiceMemos", "com.microsoft.teams2x"])
        #expect(other.matches(micRule(meetingApps)) == false)
    }

    @Test func nothingCapturingIsFalse() async {
        let (source, _, _) = await source(capturing: [])
        #expect(source.matches(micRule("\(zoomID), \(slackID)")) == false)
    }

    @Test func otherAppCapturingIsFalse() async {
        let (source, _, _) = await source(capturing: ["com.apple.VoiceMemos"])
        #expect(source.matches(micRule("\(zoomID), \(slackID)")) == false)
    }

    @Test func matchingIsCaseInsensitive() async {
        let (source, _, _) = await source(capturing: ["US.ZOOM.XOS"])
        #expect(source.matches(micRule(zoomID)) == true)
    }

    @Test func wrongTypeOrEmptyListIsNil() async {
        let (source, _, _) = await source(capturing: [zoomID])
        #expect(source.matches(micRule(zoomID, type: .runningApplication)) == nil)
        #expect(source.matches(micRule(nil)) == nil)
        #expect(source.matches(micRule("  , ")) == nil)
    }

    @Test func stopClearsData() async {
        let (source, _, _) = await source(capturing: [zoomID])
        source.stop()
        #expect(source.status == .noData)
        #expect(source.matches(micRule(zoomID)) == nil)
    }

    @Test func refreshPicksUpChanges() async {
        let (source, probe, _) = await source(capturing: [])
        #expect(source.matches(micRule(zoomID)) == false)
        probe.capturing = [zoomID]
        await source.refresh()
        #expect(source.matches(micRule(zoomID)) == true)
    }

    // MARK: Suggestions

    /// The preset as suggestions: one per video-call app, carrying its fixed display name.
    private var presetSuggestions: [RuleSuggestion] {
        MicrophoneSource.videoCallPresetObjects.map {
            RuleSuggestion(type: .microphoneInUse, object: $0, description: "Microphone in use by \($0["name"]!)")
        }
    }

    @Test func presetIsAlwaysOffered() async {
        #expect(freshSource().suggestions() == presetSuggestions)
        #expect(MicrophoneSource.videoCallPresetSuggestions == presetSuggestions)
        let (source, _, _) = await source(capturing: [])
        #expect(source.suggestions() == presetSuggestions)
    }

    @Test func presetSuggestionsCarryOneAppEach() {
        let suggestions = MicrophoneSource.videoCallPresetSuggestions
        #expect(suggestions.map { $0.object["bundleID"] } == [
            "us.zoom.xos", "com.tinyspeck.slackmacgap", "com.microsoft.teams2", "com.microsoft.teams",
            "com.cisco.webexmeetingsapp", "com.apple.FaceTime",
        ])
        #expect(suggestions.allSatisfy { $0.type == .microphoneInUse && $0.object.count == 2 })
        BundleIDVisibility.assertNone(in: suggestions.map(\.description))
    }

    @Test func presetHasFixedDisplayNames() {
        let objects = MicrophoneSource.videoCallPresetObjects
        #expect(objects == [
            ["bundleID": "us.zoom.xos", "name": "Zoom"],
            ["bundleID": "com.tinyspeck.slackmacgap", "name": "Slack"],
            ["bundleID": "com.microsoft.teams2", "name": "Microsoft Teams"],
            ["bundleID": "com.microsoft.teams", "name": "Microsoft Teams classic"],
            ["bundleID": "com.cisco.webexmeetingsapp", "name": "Webex"],
            ["bundleID": "com.apple.FaceTime", "name": "FaceTime"],
        ])
        BundleIDVisibility.assertNone(in: objects.compactMap { $0["name"] })
    }

    @Test func suggestsCapturingRegularAppsMappingHelpers() async {
        let slack = RunningApp(bundleID: slackID, name: "Slack")
        let zoom = RunningApp(bundleID: zoomID, name: "zoom.us")
        let chrome = RunningApp(bundleID: "com.google.Chrome", name: "Google Chrome")
        let canary = RunningApp(bundleID: "com.google.Chrome.canary", name: "Google Chrome Canary")
        let agent = RunningApp(bundleID: "com.example.agent", name: "Agent", isRegular: false)
        let (source, _, _) = await source(
            capturing: [
                "com.tinyspeck.slackmacgap.helper", slackID, zoomID,
                "com.google.Chrome.canary.helper", "com.example.agent", "com.unknown.process",
            ],
            running: [chrome, canary, slack, zoom, agent]
        )
        // Slack and Zoom are already offered by the preset, so only Chrome Canary is added.
        #expect(source.suggestions() == presetSuggestions + [
            RuleSuggestion(type: .microphoneInUse,
                           object: ["bundleID": "com.google.Chrome.canary", "name": "Google Chrome Canary"],
                           description: "Microphone in use by Google Chrome Canary"),
        ])
    }

    @Test func workspaceNotReadWhenNothingCaptures() async {
        let zoom = RunningApp(bundleID: zoomID, name: "zoom.us")
        let (_, _, empty) = await source(capturing: [], running: [zoom])
        #expect(empty.calls == 0)
        let (_, _, failed) = await source(capturing: nil, running: [zoom])
        #expect(failed.calls == 0)
        let (_, _, capturing) = await source(capturing: [zoomID], running: [zoom])
        #expect(capturing.calls == 1)
    }

    @Test func staleAppsDroppedWhenCaptureStops() async {
        let zoom = RunningApp(bundleID: zoomID, name: "zoom.us")
        let other = RunningApp(bundleID: "com.example.recorder", name: "Recorder")
        let (source, probe, _) = await source(capturing: [zoomID, other.bundleID], running: [zoom, other])
        #expect(source.suggestions().count == presetSuggestions.count + 1)
        probe.capturing = []
        await source.refresh()
        #expect(source.suggestions() == presetSuggestions)
    }
}
