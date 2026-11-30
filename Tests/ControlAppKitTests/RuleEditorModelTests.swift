import Foundation
import Testing
@testable import ControlAppKit

/// A coordinator with the given sources (all enabled unless `enabled` says otherwise) and a temp config dir.
@MainActor
private final class RuleHarness {
    let directory: URL
    let coordinator: ControlAppCoordinator

    init(
        contexts: [ContextItem], rules: [Rule] = [], sources: [any EvidenceSource], enabled: Set<SourceID>? = nil
    ) throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("RuleEditorModelTests-\(UUID().uuidString)", isDirectory: true)
        var settings = Settings()
        settings.switchSmoothing = false
        settings.enabledSources = enabled ?? Set(sources.map(\.id))
        let store = ConfigStore(directory: directory)
        try store.save(Configuration(contexts: contexts, rules: rules, actions: [], settings: settings))
        coordinator = ControlAppCoordinator(
            store: store,
            registry: SourceRegistry(sources: sources),
            performer: ActionPerformer(),
            scheduler: ManualScheduler(),
            timer: FakeTimer(),
            triggers: FakeTriggers()
        )
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }
}

@Suite("RuleEditorModel")
@MainActor
struct RuleEditorModelTests {
    let home = ContextItem(name: "Home", iconColor: .blue)
    let work = ContextItem(name: "Work", iconColor: .purple)

    private func makeModel(
        rules: [Rule] = [], sources: [any EvidenceSource]? = nil, enabled: Set<SourceID>? = nil
    ) throws -> (RuleHarness, RuleEditorModel) {
        let harness = try RuleHarness(
            contexts: [home, work], rules: rules,
            sources: sources ?? [KeyedSource(), ContextEvidenceSource(), TimeOfDaySource()], enabled: enabled)
        return (harness, RuleEditorModel(coordinator: harness.coordinator))
    }

    private func draft(_ type: RuleType, _ parameter: [String: String], context: UUID? = nil) -> RuleDraft {
        var draft = RuleDraft(type: type, contextID: context ?? home.id)
        draft.parameter = parameter
        return draft
    }

    private func issueFields(_ model: RuleEditorModel, _ draft: RuleDraft) -> Set<String> {
        Set(model.validationIssues(for: draft).map(\.field))
    }

    // MARK: Drafts

    @Test("a new draft uses the default confidence, is enabled, not negated and targets the given context")
    func newDraftDefaults() throws {
        let (_, model) = try makeModel()
        let draft = model.newDraft(contextID: work.id)
        #expect(draft.isNew)
        #expect(draft.confidence == 0.75)
        #expect(draft.confidence == Rule.defaultConfidence)
        #expect(draft.enabled)
        #expect(!draft.negate)
        #expect(draft.contextID == work.id)
        #expect(draft.description.isEmpty)
    }

    @Test("a new draft without a usable context falls back to the first context")
    func newDraftFallbackContext() throws {
        let (_, model) = try makeModel()
        #expect(model.newDraft(contextID: nil).contextID == home.id)
        #expect(model.newDraft(contextID: UUID()).contextID == home.id)
    }

    @Test("editing copies every rule field")
    func draftForExistingRule() throws {
        let rule = Rule(type: .wifiSSID, objects: [["ssid": "HomeNet"]], contextID: work.id, confidence: 0.6,
                        description: "Home Wi-Fi", negate: true, enabled: false)
        let (_, model) = try makeModel(rules: [rule])
        let draft = try #require(model.draft(for: rule.id))
        #expect(!draft.isNew)
        #expect(draft.id == rule.id)
        #expect(draft.type == .wifiSSID)
        #expect(draft.parameter == ["ssid": "HomeNet"])
        #expect(draft.contextID == work.id)
        #expect(draft.confidence == 0.6)
        #expect(draft.description == "Home Wi-Fi")
        #expect(draft.negate)
        #expect(!draft.enabled)
        #expect(model.draft(for: UUID()) == nil)
    }

    @Test("changing the type resets the parameters to that type's defaults")
    func changeTypeResetsParameters() {
        var draft = RuleDraft(type: .wifiSSID, contextID: home.id)
        draft.parameter = ["ssid": "HomeNet"]
        draft.changeType(to: .timeOfDay)
        #expect(draft.type == .timeOfDay)
        #expect(draft.parameter == ["day": "any", "start": "09:00", "end": "18:00"])
        draft.changeType(to: .power)
        #expect(draft.parameter == ["source": "ac"])
        draft.changeType(to: .ipAddress)
        #expect(draft.parameter.isEmpty)
    }

    @Test("every built-in rule type has catalog info with its parameter fields")
    func catalog() {
        let expected: [RuleType: [String]] = [
            .timeOfDay: ["day", "start", "end"], .wifiSSID: ["ssid"], .wifiBSSID: ["bssid"],
            .ipAddress: ["network"], .runningApplication: ["bundleID"], .activeApplication: ["bundleID"],
            .power: ["source"], .monitor: ["name", "id"], .mountedVolume: ["name"],
            .usbDevice: ["vendorID", "productID"], .audioOutput: ["name"], .shellScript: ["command"],
            .hostAvailability: ["host"], .contextActive: ["context"], .microphoneInUse: ["bundleIDs"],
        ]
        #expect(Set(RuleTypeInfo.catalog.map(\.type)) == Set(expected.keys))
        for (type, keys) in expected {
            #expect(RuleTypeInfo.info(for: type)?.fields.map(\.key) == keys, "\(type.rawValue)")
            #expect(RuleTypeInfo.info(for: type)?.title.isEmpty == false)
        }
        #expect(RuleTypeInfo.info(for: "unknown") == nil)
    }

    // MARK: Validation

    @Test("time ranges need a known day and HH:mm start and end")
    func timeValidation() throws {
        let (_, model) = try makeModel()
        #expect(model.validationIssues(for: draft(.timeOfDay, ["day": "weekday", "start": "09:00", "end": "18:00"])).isEmpty)
        #expect(model.validationIssues(for: draft(.timeOfDay, ["day": "any", "start": "22:00", "end": "07:00"])).isEmpty)
        #expect(issueFields(model, draft(.timeOfDay, ["day": "someday", "start": "09:00", "end": "18:00"])) == ["day"])
        #expect(issueFields(model, draft(.timeOfDay, ["day": "monday", "start": "25:00", "end": "18:00"])) == ["start"])
        #expect(issueFields(model, draft(.timeOfDay, ["day": "monday", "start": "09:00", "end": "9"])) == ["end"])
        #expect(issueFields(model, draft(.timeOfDay, ["day": "monday", "start": "09:00"])) == ["end"])
    }

    @Test("IP address rules need a CIDR network or a single address",
          arguments: ["192.168.1.0/24", "fd00::/64", "10.0.0.1", " 10.20.0.0/16 "])
    func validNetworks(_ network: String) throws {
        let (_, model) = try makeModel()
        #expect(model.validationIssues(for: draft(.ipAddress, ["network": network])).isEmpty)
    }

    @Test("malformed networks are rejected",
          arguments: ["", "   ", "abc", "192.168.1.0/33", "192.168.1/24", "fd00::/129", "10.0.0.0/"])
    func invalidNetworks(_ network: String) throws {
        let (_, model) = try makeModel()
        #expect(issueFields(model, draft(.ipAddress, ["network": network])) == ["network"])
    }

    @Test("text parameters must not be empty", arguments: [
        (RuleType.wifiSSID, "ssid"), (.runningApplication, "bundleID"), (.activeApplication, "bundleID"),
        (.mountedVolume, "name"), (.audioOutput, "name"), (.shellScript, "command"), (.hostAvailability, "host"),
    ])
    func nonEmpty(_ type: RuleType, _ key: String) throws {
        let (_, model) = try makeModel()
        #expect(issueFields(model, draft(type, [:])) == [key])
        #expect(issueFields(model, draft(type, [key: "  "])) == [key])
        #expect(model.validationIssues(for: draft(type, [key: "value"])).isEmpty)
    }

    @Test("BSSIDs need six hex octets")
    func bssidValidation() throws {
        let (_, model) = try makeModel()
        #expect(model.validationIssues(for: draft(.wifiBSSID, ["bssid": "AA:bb:0c:d:ee:01"])).isEmpty)
        #expect(issueFields(model, draft(.wifiBSSID, ["bssid": "aa:bb:cc"])) == ["bssid"])
        #expect(issueFields(model, draft(.wifiBSSID, ["bssid": "zz:bb:cc:dd:ee:ff"])) == ["bssid"])
    }

    @Test("power rules need ac or battery")
    func powerValidation() throws {
        let (_, model) = try makeModel()
        #expect(model.validationIssues(for: draft(.power, ["source": "battery"])).isEmpty)
        #expect(issueFields(model, draft(.power, ["source": "solar"])) == ["source"])
    }

    @Test("USB rules need a vendor ID; the product ID is optional but must parse when given")
    func usbValidation() throws {
        let (_, model) = try makeModel()
        #expect(model.validationIssues(for: draft(.usbDevice, ["vendorID": "0x05ac"])).isEmpty)
        #expect(model.validationIssues(for: draft(.usbDevice, ["vendorID": "1452", "productID": "0x8286"])).isEmpty)
        #expect(model.validationIssues(for: draft(.usbDevice, ["vendorID": "0x05ac", "productID": " "])).isEmpty)
        #expect(issueFields(model, draft(.usbDevice, [:])) == ["vendorID"])
        #expect(issueFields(model, draft(.usbDevice, ["vendorID": "apple"])) == ["vendorID"])
        #expect(issueFields(model, draft(.usbDevice, ["vendorID": "0x05ac", "productID": "0xZZ"])) == ["productID"])
    }

    @Test("monitor rules need a name or an ID")
    func monitorValidation() throws {
        let (_, model) = try makeModel()
        #expect(model.validationIssues(for: draft(.monitor, ["name": "DELL U2723QE"])).isEmpty)
        #expect(model.validationIssues(for: draft(.monitor, ["id": "1:2:3"])).isEmpty)
        #expect(issueFields(model, draft(.monitor, ["name": " ", "id": ""])) == ["name"])
    }

    @Test("context-active rules must refer to another existing context")
    func contextActiveValidation() throws {
        let (_, model) = try makeModel()
        #expect(model.validationIssues(for: draft(.contextActive, ["context": work.id.uuidString])).isEmpty)
        #expect(issueFields(model, draft(.contextActive, ["context": home.id.uuidString])) == ["context"])
        #expect(issueFields(model, draft(.contextActive, ["context": UUID().uuidString])) == ["context"])
        #expect(issueFields(model, draft(.contextActive, ["context": "nope"])) == ["context"])
    }

    @Test("a rule needs an existing context")
    func contextRequired() throws {
        let (_, model) = try makeModel()
        var missing = draft(.wifiSSID, ["ssid": "HomeNet"])
        missing.contextID = nil
        #expect(issueFields(model, missing) == [RuleValidationIssue.contextField])
        #expect(!model.isValid(missing))
        let unknown = draft(.wifiSSID, ["ssid": "HomeNet"], context: UUID())
        #expect(issueFields(model, unknown) == [RuleValidationIssue.contextField])
        #expect(model.isValid(draft(.wifiSSID, ["ssid": "HomeNet"])))
    }

    @Test("every issue carries a message")
    func issueMessages() throws {
        let (_, model) = try makeModel()
        let issues = model.validationIssues(for: draft(.timeOfDay, ["day": "x", "start": "x", "end": "x"]))
        #expect(issues.count == 3)
        #expect(issues.allSatisfy { !$0.message.isEmpty })
        #expect(model.issue(for: "start", in: draft(.timeOfDay, ["day": "any", "start": "x", "end": "10:00"])) != nil)
        #expect(model.issue(for: "end", in: draft(.timeOfDay, ["day": "any", "start": "x", "end": "10:00"])) == nil)
    }

    // MARK: Suggestions

    @Test("suggestions come from the source handling the draft's type")
    func suggestionsFromSource() throws {
        let (_, model) = try makeModel()
        let time = model.suggestions(for: .timeOfDay)
        #expect(!time.isEmpty)
        #expect(time == TimeOfDaySource().suggestions())
        let contexts = model.suggestions(for: .contextActive)
        #expect(contexts.map(\.parameter) == [["context": home.id.uuidString], ["context": work.id.uuidString]])
        #expect(model.suggestions(for: .wifiSSID).isEmpty)
    }

    @Test("Wi-Fi suggestions include scanned nearby networks, split by type")
    func wifiSuggestionsAfterScan() async throws {
        let probe = FakeWiFiProbe(current: [WiFiNetwork(ssid: "HomeNet", bssid: "aa:bb:cc:dd:ee:01")],
                                  nearby: [WiFiNetwork(ssid: "Cafe", bssid: "aa:bb:cc:dd:ee:02")])
        let wifi = WiFiSource(probe: probe, authorizer: FakeLocationAuthorizer(.authorized))
        let (_, model) = try makeModel(sources: [wifi])
        await wifi.refresh()
        #expect(model.suggestions(for: .wifiSSID).map(\.parameter) == [["ssid": "HomeNet"]])

        await model.scanNearbyNetworks()
        #expect(probe.scans == 1)
        #expect(model.suggestions(for: .wifiSSID).map(\.parameter) == [["ssid": "HomeNet"], ["ssid": "Cafe"]])
        #expect(model.suggestions(for: .wifiBSSID).map(\.parameter)
            == [["bssid": "aa:bb:cc:dd:ee:01"], ["bssid": "aa:bb:cc:dd:ee:02"]])
    }

    @Test("applying a suggestion copies its type, parameters and description")
    func applySuggestion() throws {
        let (_, model) = try makeModel()
        var draft = RuleDraft(type: .wifiSSID, contextID: home.id)
        let suggestion = RuleSuggestion(type: .timeOfDay, parameter: ["day": "weekend", "start": "00:00", "end": "00:00"],
                                        description: "Weekend, all day")
        model.apply(suggestion, to: &draft)
        #expect(draft.type == .timeOfDay)
        #expect(draft.parameter == suggestion.parameter)
        #expect(draft.description == "Weekend, all day")
        #expect(draft.contextID == home.id)
    }

    @Test("microphone rules need at least one bundle ID", arguments: ["", "  ", ",", " , ,\n"])
    func microphoneValidationFails(_ text: String) throws {
        let (_, model) = try makeModel()
        #expect(issueFields(model, draft(.microphoneInUse, ["bundleIDs": text])) == ["bundleIDs"])
        #expect(issueFields(model, draft(.microphoneInUse, [:])) == ["bundleIDs"])
    }

    @Test("a microphone rule with one bundle ID is valid")
    func microphoneValidationPasses() throws {
        let (_, model) = try makeModel()
        #expect(model.validationIssues(for: draft(.microphoneInUse, ["bundleIDs": "us.zoom.xos"])).isEmpty)
    }

    @Test("the microphone summary lists the parsed IDs in their original casing")
    func microphoneSummary() throws {
        let (_, model) = try makeModel()
        let text = model.summary(type: .microphoneInUse,
                                 parameter: ["bundleIDs": " com.apple.FaceTime,us.zoom.xos , com.apple.facetime"])
        #expect(text == "Microphone in use by com.apple.FaceTime, us.zoom.xos")
    }

    // TODO(task 7a): replace with row-based editor tests once the draft holds one row per object.
    @Test("a microphone rule's objects edit as one bundle ID list and save back as one object per ID")
    func microphoneDraftConversion() throws {
        let rule = Rule(type: .microphoneInUse,
                        objects: [["bundleID": "us.zoom.xos", "name": "zoom.us"], ["bundleID": "com.apple.FaceTime"]],
                        contextID: home.id)
        let (harness, model) = try makeModel(rules: [rule])
        #expect(model.rows.first?.description == "Microphone in use by us.zoom.xos, com.apple.FaceTime")
        var draft = try #require(model.draft(for: rule.id))
        #expect(draft.parameter == ["bundleIDs": "us.zoom.xos, com.apple.FaceTime"])

        draft.parameter["bundleIDs"] = "com.apple.FaceTime, com.tinyspeck.slackmacgap\nCOM.APPLE.FACETIME"
        #expect(model.save(draft))
        #expect(harness.coordinator.rules.first?.objects == [
            ["bundleID": "com.apple.FaceTime"], ["bundleID": "com.tinyspeck.slackmacgap"],
        ])
    }

    @Test("applying the video-call preset to an empty microphone draft fills the list and description")
    func applyPresetToEmptyMicrophoneDraft() throws {
        let (_, model) = try makeModel()
        var draft = RuleDraft(type: .microphoneInUse, contextID: home.id)
        model.apply(MicrophoneSource.videoCallPreset, to: &draft)
        #expect(draft.type == .microphoneInUse)
        #expect(draft.parameter == MicrophoneSource.videoCallPreset.parameter)
        #expect(draft.description == MicrophoneSource.videoCallPreset.description)
    }

    @Test("applying a microphone suggestion merges its IDs into the draft and keeps the description")
    func applyMicrophoneSuggestionMerges() throws {
        let (_, model) = try makeModel()
        var draft = draft(.microphoneInUse, ["bundleIDs": "us.zoom.xos"])
        draft.description = "Zoom call"
        let slack = RuleSuggestion(type: .microphoneInUse, parameter: ["bundleIDs": "com.tinyspeck.slackmacgap"],
                                   description: "Microphone in use by Slack")
        model.apply(slack, to: &draft)
        #expect(draft.parameter == ["bundleIDs": "us.zoom.xos, com.tinyspeck.slackmacgap"])
        #expect(draft.description == "Zoom call")
        // Applying again (or with different casing) does not duplicate.
        let upper = RuleSuggestion(type: .microphoneInUse, parameter: ["bundleIDs": "US.ZOOM.XOS"],
                                   description: "Microphone in use by Zoom")
        model.apply(slack, to: &draft)
        model.apply(upper, to: &draft)
        #expect(draft.parameter == ["bundleIDs": "us.zoom.xos, com.tinyspeck.slackmacgap"])
    }

    // Accepted trade-off of the merge rule: the description is not rebuilt from the merged list.
    @Test("a microphone suggestion merged into a listed draft without description names only the suggested app")
    func applyMicrophoneSuggestionToListedDraftWithoutDescription() throws {
        let (_, model) = try makeModel()
        var draft = draft(.microphoneInUse, ["bundleIDs": "us.zoom.xos"])
        draft.description = "  "
        let slack = RuleSuggestion(type: .microphoneInUse, parameter: ["bundleIDs": "com.tinyspeck.slackmacgap"],
                                   description: "Microphone in use by Slack")
        model.apply(slack, to: &draft)
        #expect(draft.parameter == ["bundleIDs": "us.zoom.xos, com.tinyspeck.slackmacgap"])
        #expect(draft.description == "Microphone in use by Slack")
    }

    @Test("a microphone suggestion applied to a draft of another type replaces it")
    func applyMicrophoneSuggestionToOtherType() throws {
        let (_, model) = try makeModel()
        var draft = draft(.wifiSSID, ["ssid": "HomeNet"])
        let zoom = RuleSuggestion(type: .microphoneInUse, parameter: ["bundleIDs": "us.zoom.xos"],
                                  description: "Microphone in use by Zoom")
        model.apply(zoom, to: &draft)
        #expect(draft.type == .microphoneInUse)
        #expect(draft.parameter == ["bundleIDs": "us.zoom.xos"])
        #expect(draft.description == "Microphone in use by Zoom")
    }

    @Test("other rule types keep replace semantics, including the description")
    func applyReplacesForOtherTypes() throws {
        let (_, model) = try makeModel()
        var draft = draft(.runningApplication, ["bundleID": "us.zoom.xos"])
        draft.description = "Old"
        let safari = RuleSuggestion(type: .runningApplication, parameter: ["bundleID": "com.apple.Safari"],
                                    description: "Safari is running")
        model.apply(safari, to: &draft)
        #expect(draft.parameter == ["bundleID": "com.apple.Safari"])
        #expect(draft.description == "Safari is running")
    }

    @Test("a microphone suggestion is selected only when all its IDs are in the draft")
    func microphoneSuggestionSelected() throws {
        let (_, model) = try makeModel()
        let pair = RuleSuggestion(type: .microphoneInUse,
                                  parameter: ["bundleIDs": "us.zoom.xos, com.tinyspeck.slackmacgap"],
                                  description: "Zoom or Slack")
        #expect(!model.isSelected(pair, in: draft(.microphoneInUse, ["bundleIDs": "us.zoom.xos"])))
        #expect(model.isSelected(pair, in: draft(.microphoneInUse,
                                                 ["bundleIDs": "com.tinyspeck.SlackMacGap, US.zoom.xos, com.apple.FaceTime"])))
        #expect(!model.isSelected(pair, in: draft(.runningApplication, ["bundleIDs": "us.zoom.xos, com.tinyspeck.slackmacgap"])))
        let empty = RuleSuggestion(type: .microphoneInUse, parameter: ["bundleIDs": ""], description: "")
        #expect(!model.isSelected(empty, in: draft(.microphoneInUse, ["bundleIDs": "us.zoom.xos"])))
    }

    @Test("other suggestions are selected when their parameters equal the draft's")
    func otherSuggestionSelected() throws {
        let (_, model) = try makeModel()
        let safari = RuleSuggestion(type: .runningApplication, parameter: ["bundleID": "com.apple.Safari"],
                                    description: "Safari is running")
        #expect(model.isSelected(safari, in: draft(.runningApplication, ["bundleID": "com.apple.Safari"])))
        #expect(!model.isSelected(safari, in: draft(.runningApplication, ["bundleID": "us.zoom.xos"])))
    }

    // MARK: Source alerts

    @Test("an unauthorized source raises an alert with its reason")
    func unauthorizedAlert() throws {
        let wifi = WiFiSource(probe: FakeWiFiProbe(current: nil), authorizer: FakeLocationAuthorizer(.denied))
        let (_, model) = try makeModel(sources: [wifi])
        let alert = try #require(model.sourceAlert(for: .wifiSSID))
        #expect(alert == .unauthorized(source: "Wi-Fi", reason: WiFiSource.unauthorizedReason))
        #expect(alert.title.contains("Wi-Fi"))
        #expect(alert.message == WiFiSource.unauthorizedReason)
    }

    @Test("a disabled source raises an alert; an enabled one without data does not")
    func disabledAlert() throws {
        let (_, model) = try makeModel(enabled: [.contextEvidence])
        #expect(model.sourceAlert(for: .timeOfDay) == .disabled(source: "Time of Day"))
        #expect(model.sourceAlert(for: .contextActive) == nil)
        #expect(model.sourceAlert(for: .timeOfDay)?.message.isEmpty == false)
    }

    @Test("a type without a registered source is reported as unavailable")
    func unavailableAlert() throws {
        let (_, model) = try makeModel()
        #expect(model.sourceAlert(for: .usbDevice) == .unavailable)
    }

    // MARK: Rows

    @Test("rows show live match state, context, confidence and flags")
    func rows() async throws {
        let keyed = KeyedSource()
        keyed.matchingKeys = ["a"]
        let matching = Rule(type: KeyedSource.ruleType, objects: [["key": "a"]], contextID: home.id,
                            confidence: 0.9, description: "Key A")
        let notMatching = Rule(type: KeyedSource.ruleType, objects: [["key": "b"]], contextID: work.id,
                               confidence: 0.5, description: "Key B")
        let negated = Rule(type: KeyedSource.ruleType, objects: [["key": "b"]], contextID: work.id, negate: true)
        let disabled = Rule(type: KeyedSource.ruleType, objects: [["key": "a"]], contextID: home.id, enabled: false)
        let noData = Rule(type: KeyedSource.ruleType, objects: [[:]], contextID: home.id)
        let (_, model) = try makeModel(rules: [matching, notMatching, negated, disabled, noData],
                                       sources: [keyed, ContextEvidenceSource()])

        let rows = model.rows
        #expect(rows.map(\.id) == [matching.id, notMatching.id, negated.id, disabled.id, noData.id])
        #expect(rows.map(\.matchState) == [.matching, .notMatching, .matching, .disabled, .unknown])
        #expect(rows[0].description == "Key A")
        #expect(rows[0].contextName == "Home")
        #expect(rows[1].contextName == "Work")
        #expect(rows[0].contextColor == .blue)
        #expect(rows[0].confidenceText == "90%")
        #expect(rows[1].confidenceText == "50%")
        #expect(rows[2].negate)
        #expect(!rows[3].enabled)
        #expect(rows[0].alert == nil)
    }

    @Test("rows of a disabled or unauthorized source are unknown and carry the alert")
    func rowAlerts() throws {
        let wifi = WiFiSource(probe: FakeWiFiProbe(current: nil), authorizer: FakeLocationAuthorizer(.denied))
        let rule = Rule(type: .wifiSSID, objects: [["ssid": "HomeNet"]], contextID: home.id)
        let (_, model) = try makeModel(rules: [rule], sources: [wifi])
        let row = try #require(model.rows.first)
        #expect(row.matchState == .unknown)
        #expect(row.alert == .unauthorized(source: "Wi-Fi", reason: WiFiSource.unauthorizedReason))
    }

    @Test("rows without a description fall back to a summary of the parameters")
    func rowSummary() throws {
        let rule = Rule(type: .wifiSSID, objects: [["ssid": "HomeNet"]], contextID: home.id)
        let other = Rule(type: .contextActive, objects: [["context": work.id.uuidString]], contextID: home.id)
        let (_, model) = try makeModel(rules: [rule, other])
        #expect(model.rows.map(\.description) == ["Wi-Fi network is HomeNet", "Context Work is active"])
        #expect(model.rows.first?.typeTitle == "Wi-Fi network")
    }

    @Test("alerts lists each affected source once")
    func alertsSummary() throws {
        let wifi = WiFiSource(probe: FakeWiFiProbe(current: nil), authorizer: FakeLocationAuthorizer(.denied))
        let rules = [
            Rule(type: .wifiSSID, objects: [["ssid": "A"]], contextID: home.id),
            Rule(type: .wifiBSSID, objects: [["bssid": "aa:bb:cc:dd:ee:ff"]], contextID: home.id),
            Rule(type: .timeOfDay, objects: [["day": "any", "start": "09:00", "end": "10:00"]], contextID: home.id),
        ]
        let (_, model) = try makeModel(rules: rules, sources: [wifi, TimeOfDaySource()], enabled: [.wifi])
        #expect(model.alerts == [
            .unauthorized(source: "Wi-Fi", reason: WiFiSource.unauthorizedReason),
            .disabled(source: "Time of Day"),
        ])
    }

    // MARK: Save / remove

    @Test("saving a new draft adds a rule with trimmed parameters and selects it")
    func saveNew() throws {
        let (harness, model) = try makeModel()
        var draft = model.newDraft(contextID: work.id)
        draft.changeType(to: .usbDevice)
        draft.parameter = ["vendorID": " 0x05ac ", "productID": "  "]
        draft.confidence = 0.6
        draft.description = "  Apple keyboard  "
        draft.negate = true
        #expect(model.save(draft))
        let rule = try #require(harness.coordinator.rules.first)
        #expect(harness.coordinator.rules.count == 1)
        #expect(rule.type == .usbDevice)
        #expect(rule.objects == [["vendorID": "0x05ac"]])
        #expect(rule.contextID == work.id)
        #expect(rule.confidence == 0.6)
        #expect(rule.description == "Apple keyboard")
        #expect(rule.negate)
        #expect(rule.enabled)
        #expect(model.selectedID == rule.id)
        #expect(model.errorMessage == nil)
    }

    @Test("an empty description is replaced by the parameter summary")
    func saveSummaryDescription() throws {
        let (harness, model) = try makeModel()
        var draft = model.newDraft(contextID: home.id)
        draft.changeType(to: .ipAddress)
        draft.parameter = ["network": "10.0.0.0/8"]
        #expect(model.save(draft))
        #expect(harness.coordinator.rules.first?.description == "IP address in 10.0.0.0/8")
    }

    @Test("an invalid draft is not saved")
    func saveInvalid() throws {
        let (harness, model) = try makeModel()
        var draft = model.newDraft(contextID: home.id)
        draft.changeType(to: .ipAddress)
        draft.parameter = ["network": "nope"]
        #expect(!model.save(draft))
        #expect(harness.coordinator.rules.isEmpty)
    }

    @Test("saving an existing draft updates the rule in place")
    func saveExisting() throws {
        let rule = Rule(type: .wifiSSID, objects: [["ssid": "HomeNet"]], contextID: home.id, description: "Home")
        let (harness, model) = try makeModel(rules: [rule])
        var draft = try #require(model.draft(for: rule.id))
        draft.parameter["ssid"] = "Office"
        draft.contextID = work.id
        draft.confidence = 0.95
        #expect(model.save(draft))
        #expect(harness.coordinator.rules.count == 1)
        #expect(harness.coordinator.rules.first?.id == rule.id)
        #expect(harness.coordinator.rules.first?.objects == [["ssid": "Office"]])
        #expect(harness.coordinator.rules.first?.contextID == work.id)
        #expect(harness.coordinator.rules.first?.confidence == 0.95)
    }

    @Test("saving a rule that vanished reports an error")
    func saveVanished() throws {
        let rule = Rule(type: .wifiSSID, objects: [["ssid": "HomeNet"]], contextID: home.id)
        let (harness, model) = try makeModel(rules: [rule])
        let draft = try #require(model.draft(for: rule.id))
        harness.coordinator.removeRule(rule.id)
        #expect(!model.save(draft))
        #expect(model.errorMessage != nil)
    }

    @Test("the selection is cleared when the selected rule is removed with its context")
    func selectionClearedByCascadeRemoval() throws {
        let rule = Rule(type: .wifiSSID, objects: [["ssid": "HomeNet"]], contextID: home.id)
        let (harness, model) = try makeModel(rules: [rule])
        model.selectedID = rule.id
        #expect(model.selectedID == rule.id)
        harness.coordinator.removeContext(home.id)
        #expect(model.selectedID == nil)
    }

    @Test("toggling enabled and removing go through the coordinator")
    func toggleAndRemove() throws {
        let rule = Rule(type: .wifiSSID, objects: [["ssid": "HomeNet"]], contextID: home.id)
        let (harness, model) = try makeModel(rules: [rule])
        model.selectedID = rule.id
        model.setEnabled(false, for: rule.id)
        #expect(harness.coordinator.rules.first?.enabled == false)
        model.setNegate(true, for: rule.id)
        #expect(harness.coordinator.rules.first?.negate == true)
        model.remove(rule.id)
        #expect(harness.coordinator.rules.isEmpty)
        #expect(model.selectedID == nil)
    }

    @Test("context options list the tree in pre-order")
    func contextOptions() throws {
        let (_, model) = try makeModel()
        #expect(model.contextOptions.map(\.name) == ["Home", "Work"])
    }
}
