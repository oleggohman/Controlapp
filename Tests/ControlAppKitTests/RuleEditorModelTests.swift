import AppKit
import Foundation
import Testing
@testable import ControlAppKit

/// A coordinator with the given sources (all enabled unless `enabled` says otherwise) and a temp config dir.
@MainActor
private final class RuleHarness {
    let directory: URL
    let coordinator: ControlAppCoordinator

    init(
        contexts: [ContextItem], rules: [Rule] = [], sources: [any EvidenceSource], enabled: Set<SourceID>? = nil,
        applications: ApplicationCatalog = .empty()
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
            triggers: FakeTriggers(),
            applications: applications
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
        rules: [Rule] = [], sources: [any EvidenceSource]? = nil, enabled: Set<SourceID>? = nil,
        applications: ApplicationCatalog = .empty()
    ) throws -> (RuleHarness, RuleEditorModel) {
        let harness = try RuleHarness(
            contexts: [home, work], rules: rules,
            sources: sources ?? [KeyedSource(), ContextEvidenceSource(), TimeOfDaySource()], enabled: enabled,
            applications: applications)
        return (harness, RuleEditorModel(coordinator: harness.coordinator))
    }

    /// A draft of `type` with one row per object (a single row when one parameter set is given).
    private func draft(_ type: RuleType, _ parameter: [String: String], context: UUID? = nil) -> RuleDraft {
        draft(type, rows: [parameter], context: context)
    }

    private func draft(_ type: RuleType, rows: [[String: String]], context: UUID? = nil) -> RuleDraft {
        RuleDraft(type: type, rows: rows, contextID: context ?? home.id)
    }

    /// Installed apps known to the catalog's index (after `refresh()`).
    private func catalog(_ apps: [(String, String)]) async -> ApplicationCatalog {
        let installed = apps.map {
            InstalledApplication(bundleID: $0.0, name: $0.1, url: URL(fileURLWithPath: "/Applications/\($0.1).app"))
        }
        let catalog = ApplicationCatalog(enumerator: FixedApplicationEnumerator(installed),
                                         lookup: FixedApplicationLookup())
        await catalog.refresh()
        return catalog
    }

    private func suggestion(_ type: RuleType, _ object: [String: String], _ text: String = "Suggested") -> RuleSuggestion {
        RuleSuggestion(type: type, object: object, description: text)
    }

    private let zoom = ["bundleID": "us.zoom.xos", "name": "Zoom"]
    private let slack = ["bundleID": "com.tinyspeck.slackmacgap", "name": "Slack"]
    private let safari = ["bundleID": "com.apple.Safari", "name": "Safari"]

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
        #expect(draft.rows == [["ssid": "HomeNet"]])
        #expect(!draft.descriptionFromSuggestion)
        #expect(draft.contextID == work.id)
        #expect(draft.confidence == 0.6)
        #expect(draft.description == "Home Wi-Fi")
        #expect(draft.negate)
        #expect(!draft.enabled)
        #expect(model.draft(for: UUID()) == nil)
    }

    @Test("changing the type resets the rows to one default row of that type")
    func changeTypeResetsRows() {
        var draft = RuleDraft(type: .wifiSSID, contextID: home.id)
        #expect(draft.rows == [[:]])
        draft.rows = [["ssid": "HomeNet"], ["ssid": "Office"]]
        draft.changeType(to: .timeOfDay)
        #expect(draft.type == .timeOfDay)
        #expect(draft.rows == [["day": "any", "start": "09:00", "end": "18:00"]])
        draft.changeType(to: .power)
        #expect(draft.rows == [["source": "ac"]])
        draft.changeType(to: .ipAddress)
        #expect(draft.rows == [[:]])
    }

    @Test("row IDs stay one per row and follow their rows through every change")
    func rowIDsFollowRows() throws {
        let (_, model) = try makeModel()
        var draft = draft(.wifiSSID, rows: [["ssid": "A"], ["ssid": "B"], ["ssid": "C"]])
        #expect(draft.rowIDs.count == 3)
        #expect(Set(draft.rowIDs).count == 3)
        let ids = draft.rowIDs

        draft.rows[1]["ssid"] = "B2"
        #expect(draft.rowIDs == ids)
        draft.removeRow(at: 0)
        #expect(draft.rowIDs == [ids[1], ids[2]])
        draft.removeRow(at: 9)
        #expect(draft.rowIDs == [ids[1], ids[2]])
        draft.addRow()
        #expect(draft.rowIDs.count == 3)
        #expect(Array(draft.rowIDs.prefix(2)) == [ids[1], ids[2]])
        #expect(!ids.contains(draft.rowIDs[2]))

        // A suggestion fills the empty row in place, then appends.
        let filled = draft.rowIDs
        model.apply(suggestion(.wifiSSID, ["ssid": "D"]), to: &draft)
        #expect(draft.rowIDs == filled)
        model.apply(suggestion(.wifiSSID, ["ssid": "E"]), to: &draft)
        #expect(draft.rowIDs.count == draft.rows.count)
        #expect(Array(draft.rowIDs.prefix(3)) == filled)

        // New rows of another type get new IDs.
        let before = draft.rowIDs
        draft.changeType(to: .timeOfDay)
        #expect(draft.rowIDs.count == 1)
        #expect(!before.contains(draft.rowIDs[0]))
        let time = draft.rowIDs
        model.apply(suggestion(.wifiSSID, ["ssid": "F"]), to: &draft)
        #expect(draft.rowIDs.count == 1)
        #expect(draft.rowIDs != time)

        model.addAllVideoCallApps(to: &draft)
        #expect(draft.rowIDs.count == draft.rows.count)
        #expect(Set(draft.rowIDs).count == draft.rows.count)
        let apps = draft.rowIDs
        model.addApplication(["bundleID": "com.example.app", "name": "App"], to: &draft, focusedRow: nil)
        #expect(draft.rowIDs.count == draft.rows.count)
        #expect(Array(draft.rowIDs.prefix(apps.count)) == apps)

        draft.rows = []
        #expect(draft.rowIDs.isEmpty)
    }

    @Test("every built-in rule type has catalog info with its per-row fields")
    func catalog() {
        let expected: [RuleType: [String]] = [
            .timeOfDay: ["day", "start", "end"], .wifiSSID: ["ssid"], .wifiBSSID: ["bssid"],
            .ipAddress: ["network"], .runningApplication: ["bundleID"], .activeApplication: ["bundleID"],
            .power: ["source"], .monitor: ["name", "id"], .mountedVolume: ["name"],
            .usbDevice: ["vendorID", "productID"], .audioOutput: ["name"], .shellScript: ["command"],
            .hostAvailability: ["host"], .contextActive: ["context"], .microphoneInUse: ["bundleID"],
        ]
        #expect(Set(RuleTypeInfo.catalog.map(\.type)) == Set(expected.keys))
        for (type, keys) in expected {
            #expect(RuleTypeInfo.info(for: type)?.fields.map(\.key) == keys, "\(type.rawValue)")
            #expect(RuleTypeInfo.info(for: type)?.title.isEmpty == false)
        }
        #expect(RuleTypeInfo.info(for: "unknown") == nil)
        // Apps are picked, never typed as bundle IDs.
        for type in [RuleType.runningApplication, .activeApplication, .microphoneInUse] {
            #expect(RuleTypeInfo.info(for: type)?.fields.first?.kind == .application, "\(type.rawValue)")
        }
    }

    @Test("only power rules are limited to one row")
    func rowLimits() {
        #expect(RuleTypeInfo.info(for: .power)?.allowsMultipleRows == false)
        for info in RuleTypeInfo.catalog where info.type != .power {
            #expect(info.allowsMultipleRows, "\(info.type.rawValue)")
        }
    }

    // MARK: Rows

    @Test("rows are added with the type's default object and removed by index")
    func addAndRemoveRows() {
        var draft = RuleDraft(type: .timeOfDay, contextID: home.id)
        #expect(draft.canAddRow)
        draft.addRow()
        #expect(draft.rows.count == 2)
        #expect(draft.rows[1] == ["day": "any", "start": "09:00", "end": "18:00"])
        draft.rows[1]["start"] = "13:00"
        draft.removeRow(at: 0)
        #expect(draft.rows == [["day": "any", "start": "13:00", "end": "18:00"]])
        // Out-of-range indices are ignored.
        draft.removeRow(at: 5)
        draft.removeRow(at: -1)
        #expect(draft.rows.count == 1)
    }

    @Test("a power draft cannot get a second row")
    func powerSingleRow() {
        var draft = RuleDraft(type: .power, contextID: home.id)
        #expect(!draft.canAddRow)
        draft.addRow()
        #expect(draft.rows == [["source": "ac"]])
    }

    @Test("a row can be removed only while the draft has more than one")
    func canRemoveRow() {
        var draft = RuleDraft(type: .wifiSSID, contextID: home.id)
        #expect(!draft.canRemoveRow)
        draft.addRow()
        #expect(draft.canRemoveRow)
        draft.rows = []
        #expect(!draft.canRemoveRow)
        // A power draft loaded with two rows can drop the extra one.
        let power = RuleDraft(type: .power, rows: [["source": "ac"], ["source": "battery"]], contextID: home.id)
        #expect(power.canRemoveRow)
    }

    @Test("the add-row button names what a row holds")
    func addRowTitles() {
        let titles = Dictionary(uniqueKeysWithValues: RuleTypeInfo.catalog.map { ($0.type, $0.addRowTitle) })
        #expect(titles[.wifiSSID] == "Add network")
        #expect(titles[.timeOfDay] == "Add time range")
        #expect(titles[.runningApplication] == "Add application")
        #expect(titles[.activeApplication] == "Add application")
        #expect(titles[.microphoneInUse] == "Add application")
        #expect(titles[.contextActive] == "Add context")
        for (type, title) in titles {
            #expect(title.hasPrefix("Add "), "\(type.rawValue)")
        }
    }

    @Test("an app row's URL comes from the catalog; unknown or blank apps have none")
    func applicationURL() async throws {
        let apps = await catalog([("com.apple.Safari", "Safari")])
        let (_, model) = try makeModel(applications: apps)
        #expect(model.applicationURL(of: ["bundleID": " com.apple.safari "])?.path == "/Applications/Safari.app")
        #expect(model.applicationURL(of: ["bundleID": "com.example.missing", "name": "Missing"]) == nil)
        #expect(model.applicationURL(of: [:]) == nil)
    }

    @Test("issues show once a field has a value, the rows issue always, everything after a failed save")
    func visibleIssues() throws {
        let (_, model) = try makeModel()
        // Row 0 blank start, row 1 has a bad start.
        let ranges = draft(.timeOfDay, rows: [["day": "any", "start": "", "end": "10:00"],
                                              ["day": "any", "start": "25:00", "end": "10:00"]])
        #expect(model.visibleIssue(for: "start", row: 0, in: ranges, showingAll: false) == nil)
        #expect(model.visibleIssue(for: "start", row: 0, in: ranges, showingAll: true) != nil)
        #expect(model.visibleIssue(for: "start", row: 1, in: ranges, showingAll: false) != nil)
        #expect(model.visibleIssue(for: "end", row: 1, in: ranges, showingAll: false) == nil)

        var noContext = draft(.wifiSSID, ["ssid": "Home"])
        noContext.contextID = nil
        #expect(model.visibleIssue(for: RuleValidationIssue.contextField, row: nil, in: noContext,
                                   showingAll: false) == nil)
        #expect(model.visibleIssue(for: RuleValidationIssue.contextField, row: nil, in: noContext,
                                   showingAll: true) != nil)

        // Row-list problems are shown right away: no rows, or a power rule with two.
        #expect(model.visibleIssue(for: RuleValidationIssue.rowsField, row: nil, in: draft(.wifiSSID, rows: []),
                                   showingAll: false) == "Add at least one entry.")
        let power = draft(.power, rows: [["source": "ac"], ["source": "battery"]])
        #expect(model.visibleIssue(for: RuleValidationIssue.rowsField, row: nil, in: power, showingAll: false) != nil)
    }

    @Test("a row's messages are listed once each, in field order")
    func rowIssuesDeduplicated() throws {
        let (_, model) = try makeModel()
        let bad = draft(.timeOfDay, rows: [["day": "any", "start": "09:00", "end": "18:00"],
                                           ["day": "any", "start": "x", "end": "25:00"]])
        let messages = model.visibleIssues(row: 1, in: bad, showingAll: false)
        #expect(messages.count == 1)
        #expect(messages == [model.issue(for: "start", row: 1, in: bad)].compactMap { $0 })
        #expect(model.visibleIssues(row: 0, in: bad, showingAll: false).isEmpty)
        #expect(model.visibleIssues(row: 7, in: bad, showingAll: true).isEmpty)
        // Unknown types have no fields to report.
        #expect(model.visibleIssues(row: 0, in: draft(RuleType(rawValue: "custom"), ["k": "v"]),
                                    showingAll: true).isEmpty)
    }

    @Test("edits address a row by its ID: a removed row's ID writes nothing, a later row's ID follows its row")
    func setValueByRowID() throws {
        var draft = RuleDraft(type: .wifiSSID, rows: [["ssid": "A"], ["ssid": "B"], ["ssid": "C"]], contextID: nil)
        let ids = draft.rowIDs
        #expect(draft.index(ofRow: ids[1]) == 1)
        draft.removeRow(at: 1)
        #expect(draft.index(ofRow: ids[1]) == nil)
        #expect(draft.index(ofRow: ids[2]) == 1)
        #expect(draft.setValue("late", forKey: "ssid", row: ids[1]) == nil)
        #expect(draft.rows == [["ssid": "A"], ["ssid": "C"]])
        #expect(draft.setValue("C2", forKey: "ssid", row: ids[2]) == 1)
        #expect(draft.rows == [["ssid": "A"], ["ssid": "C2"]])
        #expect(draft.rowIDs == [ids[0], ids[2]])
        // Like any row edit, it clears a description taken from a suggestion.
        draft.setSuggestedDescription("Home Wi-Fi")
        draft.setValue("A2", forKey: "ssid", row: ids[0])
        #expect(draft.description.isEmpty)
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
        #expect(model.issue(for: "start", row: 0, in: draft(.timeOfDay, ["day": "any", "start": "x", "end": "10:00"])) != nil)
        #expect(model.issue(for: "end", row: 0, in: draft(.timeOfDay, ["day": "any", "start": "x", "end": "10:00"])) == nil)
    }

    @Test("issues carry the index of the row they belong to")
    func perRowIssues() throws {
        let (_, model) = try makeModel()
        let draft = draft(.wifiSSID, rows: [["ssid": "Home"], ["ssid": "  "], ["ssid": "Office"]])
        // A blank row next to valid ones is ignored (dropped on save).
        #expect(model.validationIssues(for: draft).isEmpty)

        let bad = self.draft(.ipAddress, rows: [["network": "10.0.0.0/8"], ["network": "nope"]])
        let issues = model.validationIssues(for: bad)
        #expect(issues.map(\.field) == ["network"])
        #expect(issues.map(\.row) == [1])
        #expect(model.issue(for: "network", row: 1, in: bad) != nil)
        #expect(model.issue(for: "network", row: 0, in: bad) == nil)
    }

    @Test("a rule needs at least one valid row")
    func atLeastOneRow() throws {
        let (_, model) = try makeModel()
        let none = draft(.wifiSSID, rows: [])
        #expect(model.validationIssues(for: none).map(\.field) == [RuleValidationIssue.rowsField])
        #expect(model.issue(for: RuleValidationIssue.rowsField, in: none) != nil)
        #expect(!model.isValid(none))
        // Only blank rows: the first row reports what is missing.
        let blank = draft(.wifiSSID, rows: [[:], ["ssid": " "]])
        let issues = model.validationIssues(for: blank)
        #expect(issues.map(\.field) == ["ssid"])
        #expect(issues.map(\.row) == [0])
    }

    @Test("a power rule with two rows is invalid")
    func powerTwoRows() throws {
        let (_, model) = try makeModel()
        let two = draft(.power, rows: [["source": "ac"], ["source": "battery"]])
        #expect(model.validationIssues(for: two).map(\.field) == [RuleValidationIssue.rowsField])
        #expect(model.isValid(draft(.power, rows: [["source": "battery"]])))
    }

    @Test("app rows need an application")
    func appRowValidation() throws {
        let (_, model) = try makeModel()
        for type in [RuleType.runningApplication, .activeApplication, .microphoneInUse] {
            #expect(model.validationIssues(for: draft(type, rows: [zoom, slack])).isEmpty, "\(type.rawValue)")
            #expect(model.validationIssues(for: draft(type, rows: [["bundleID": "us.zoom.xos"]])).isEmpty)
            #expect(issueFields(model, draft(type, [:])) == ["bundleID"])
            #expect(issueFields(model, draft(type, ["bundleID": "  "])) == ["bundleID"])
        }
    }

    @Test("rule types the editor does not know keep their rows unvalidated")
    func unknownTypeRows() throws {
        let (_, model) = try makeModel()
        #expect(model.validationIssues(for: draft(KeyedSource.ruleType, rows: [[:]])).isEmpty)
    }

    // MARK: Suggestions

    @Test("suggestions come from the source handling the draft's type")
    func suggestionsFromSource() throws {
        let (_, model) = try makeModel()
        let time = model.suggestions(for: .timeOfDay)
        #expect(!time.isEmpty)
        #expect(time == TimeOfDaySource().suggestions())
        let contexts = model.suggestions(for: .contextActive)
        #expect(contexts.map(\.object) == [["context": home.id.uuidString], ["context": work.id.uuidString]])
        #expect(model.suggestions(for: .wifiSSID).isEmpty)
    }

    @Test("Wi-Fi suggestions include scanned nearby networks, split by type")
    func wifiSuggestionsAfterScan() async throws {
        let probe = FakeWiFiProbe(current: [WiFiNetwork(ssid: "HomeNet", bssid: "aa:bb:cc:dd:ee:01")],
                                  nearby: [WiFiNetwork(ssid: "Cafe", bssid: "aa:bb:cc:dd:ee:02")])
        let wifi = WiFiSource(probe: probe, authorizer: FakeLocationAuthorizer(.authorized))
        let (_, model) = try makeModel(sources: [wifi])
        await wifi.refresh()
        #expect(model.suggestions(for: .wifiSSID).map(\.object) == [["ssid": "HomeNet"]])

        await model.scanNearbyNetworks()
        #expect(probe.scans == 1)
        #expect(model.suggestions(for: .wifiSSID).map(\.object) == [["ssid": "HomeNet"], ["ssid": "Cafe"]])
        #expect(model.suggestions(for: .wifiBSSID).map(\.object)
            == [["bssid": "aa:bb:cc:dd:ee:01"], ["bssid": "aa:bb:cc:dd:ee:02"]])
    }

    @Test("a suggestion of another type switches the draft to that type with the suggested row")
    func applySuggestionOfOtherType() throws {
        let (_, model) = try makeModel()
        var draft = draft(.wifiSSID, rows: [["ssid": "Home"], ["ssid": "Office"]])
        let weekend = suggestion(.timeOfDay, ["day": "weekend", "start": "00:00", "end": "00:00"], "Weekend, all day")
        model.apply(weekend, to: &draft)
        #expect(draft.type == .timeOfDay)
        #expect(draft.rows == [weekend.object])
        #expect(draft.description == "Weekend, all day")
        #expect(draft.descriptionFromSuggestion)
        #expect(draft.contextID == home.id)
    }

    @Test("applying a suggestion fills the empty row of a new draft")
    func applyFillsEmptyRow() throws {
        let (_, model) = try makeModel()
        var draft = RuleDraft(type: .wifiSSID, contextID: home.id)
        model.apply(suggestion(.wifiSSID, ["ssid": "Home"], "Wi-Fi network Home"), to: &draft)
        #expect(draft.rows == [["ssid": "Home"]])
        #expect(draft.description == "Wi-Fi network Home")
        #expect(draft.descriptionFromSuggestion)
    }

    @Test("a suggestion replaces the untouched default row of a new time-of-day draft")
    func applyReplacesDefaultRow() throws {
        let (_, model) = try makeModel()
        var draft = RuleDraft(type: .timeOfDay, contextID: home.id)
        let night = suggestion(.timeOfDay, ["day": "any", "start": "22:00", "end": "07:00"], "Night")
        model.apply(night, to: &draft)
        #expect(draft.rows == [night.object])
    }

    @Test("a saved rule's only row is kept even when it equals the type's default")
    func applyKeepsSavedDefaultRow() throws {
        let (_, model) = try makeModel()
        let everyDay = ["day": "any", "start": "09:00", "end": "18:00"]
        var draft = RuleDraft(id: UUID(), type: .timeOfDay, rows: [everyDay], contextID: home.id)
        let night = suggestion(.timeOfDay, ["day": "any", "start": "22:00", "end": "07:00"], "Night")
        model.apply(night, to: &draft)
        #expect(draft.rows == [everyDay, night.object])
    }

    @Test("applying an already selected suggestion changes nothing")
    func applySelectedIsNoOp() throws {
        let (_, model) = try makeModel()
        let original = draft(.wifiSSID, ["ssid": "Home"])
        var draft = original
        model.apply(suggestion(.wifiSSID, ["ssid": "Home"], "Wi-Fi network Home"), to: &draft)
        #expect(draft == original)
        #expect(draft.description.isEmpty)
    }

    @Test("applying a suggestion appends a row and never duplicates one")
    func applyAppends() throws {
        let (_, model) = try makeModel()
        var draft = draft(.wifiSSID, ["ssid": "Home"])
        model.apply(suggestion(.wifiSSID, ["ssid": "Home-5G"]), to: &draft)
        #expect(draft.rows == [["ssid": "Home"], ["ssid": "Home-5G"]])
        model.apply(suggestion(.wifiSSID, ["ssid": "Home-5G"]), to: &draft)
        model.apply(suggestion(.wifiSSID, ["ssid": "Home"]), to: &draft)
        #expect(draft.rows == [["ssid": "Home"], ["ssid": "Home-5G"]])
    }

    @Test("applying a suggestion fills the focused empty row instead of appending")
    func applyFillsFocusedRow() throws {
        let (_, model) = try makeModel()
        var draft = draft(.wifiSSID, rows: [["ssid": "Home"], [:], ["ssid": ""]])
        model.apply(suggestion(.wifiSSID, ["ssid": "Office"]), to: &draft, focusedRow: 2)
        #expect(draft.rows == [["ssid": "Home"], [:], ["ssid": "Office"]])
        // A focused row that is not empty is kept; the first empty row is filled instead.
        model.apply(suggestion(.wifiSSID, ["ssid": "Cafe"]), to: &draft, focusedRow: 0)
        #expect(draft.rows == [["ssid": "Home"], ["ssid": "Cafe"], ["ssid": "Office"]])
    }

    @Test("app suggestions are matched by bundle ID, case-insensitively, ignoring the name")
    func appSuggestionKeyFields() throws {
        let (_, model) = try makeModel()
        var draft = draft(.runningApplication, ["bundleID": "US.ZOOM.XOS", "name": "zoom.us"])
        let zoomSuggestion = suggestion(.runningApplication, zoom, "Zoom is running")
        #expect(model.isSelected(zoomSuggestion, in: draft))
        model.apply(zoomSuggestion, to: &draft)
        #expect(draft.rows == [["bundleID": "US.ZOOM.XOS", "name": "zoom.us"]])
        let slackSuggestion = suggestion(.runningApplication, slack, "Slack is running")
        #expect(!model.isSelected(slackSuggestion, in: draft))
        model.apply(slackSuggestion, to: &draft)
        #expect(draft.rows == [["bundleID": "US.ZOOM.XOS", "name": "zoom.us"], slack])
        #expect(model.isSelected(slackSuggestion, in: draft))
    }

    @Test("a suggestion is selected when any row has its key fields")
    func suggestionSelected() throws {
        let (_, model) = try makeModel()
        let home = suggestion(.wifiSSID, ["ssid": "Home"])
        #expect(model.isSelected(home, in: draft(.wifiSSID, rows: [["ssid": "Office"], ["ssid": " Home "]])))
        #expect(!model.isSelected(home, in: draft(.wifiSSID, rows: [["ssid": "home"]])))
        #expect(!model.isSelected(home, in: draft(.mountedVolume, rows: [["name": "Home"]])))
        // Monitor rows compare name and ID: both are key fields there.
        let dell = suggestion(.monitor, ["name": "DELL", "id": "1:2:3"])
        #expect(model.isSelected(dell, in: draft(.monitor, ["name": "DELL", "id": "1:2:3"])))
        #expect(!model.isSelected(dell, in: draft(.monitor, ["name": "DELL", "id": "9:9:9"])))
        // Values the row lacks count as empty.
        let usb = suggestion(.usbDevice, ["vendorID": "0x05ac"])
        #expect(model.isSelected(usb, in: draft(.usbDevice, ["vendorID": "0x05ac", "productID": ""])))
    }

    @Test("a power suggestion replaces the single power row")
    func powerSuggestionReplaces() throws {
        let (_, model) = try makeModel()
        var draft = RuleDraft(type: .power, contextID: home.id)
        let battery = suggestion(.power, ["source": "battery"], "Running on battery")
        model.apply(battery, to: &draft)
        #expect(draft.rows == [["source": "battery"]])
        #expect(model.isSelected(battery, in: draft))
    }

    @Test("the microphone preset is offered one app per suggestion; applying appends that app")
    func microphonePresetSuggestions() throws {
        let microphone = MicrophoneSource(probe: FakeMicrophoneProbe(capturing: nil))
        let (_, model) = try makeModel(sources: [microphone])
        let suggestions = model.suggestions(for: .microphoneInUse)
        #expect(suggestions.map(\.object) == MicrophoneSource.videoCallPresetObjects)

        var draft = RuleDraft(type: .microphoneInUse, contextID: home.id)
        model.apply(suggestions[0], to: &draft)
        model.apply(suggestions[1], to: &draft)
        model.apply(suggestions[0], to: &draft)
        #expect(draft.rows == [zoom, slack])
        #expect(model.isSelected(suggestions[1], in: draft))
        #expect(!model.isSelected(suggestions[2], in: draft))
    }

    @Test("adding all video-call apps appends only the missing ones")
    func addAllVideoCallApps() throws {
        let (_, model) = try makeModel()
        var draft = draft(.microphoneInUse, rows: [["bundleID": "COM.tinyspeck.slackmacgap", "name": "Slack"], safari])
        #expect(!model.hasAllVideoCallApps(in: draft))
        model.addAllVideoCallApps(to: &draft)
        let preset = MicrophoneSource.videoCallPresetObjects
        #expect(draft.rows == [["bundleID": "COM.tinyspeck.slackmacgap", "name": "Slack"], safari]
            + preset.filter { $0["bundleID"] != "com.tinyspeck.slackmacgap" })
        #expect(model.hasAllVideoCallApps(in: draft))
        model.addAllVideoCallApps(to: &draft)
        #expect(draft.rows.count == 2 + preset.count - 1)

        // A new draft (one empty row) of another type becomes a microphone rule with exactly the preset apps.
        var fresh = RuleDraft(type: .wifiSSID, contextID: home.id)
        model.addAllVideoCallApps(to: &fresh)
        #expect(fresh.type == .microphoneInUse)
        #expect(fresh.rows == preset)
    }

    // MARK: Descriptions

    @Test("a suggested description is cleared when the rows change")
    func suggestedDescriptionCleared() throws {
        let (_, model) = try makeModel()
        var draft = RuleDraft(type: .wifiSSID, contextID: home.id)
        model.apply(suggestion(.wifiSSID, ["ssid": "Home"], "Wi-Fi network Home"), to: &draft)
        #expect(draft.description == "Wi-Fi network Home")
        model.apply(suggestion(.wifiSSID, ["ssid": "Home-5G"], "Wi-Fi network Home-5G"), to: &draft)
        #expect(draft.description.isEmpty)
        #expect(!draft.descriptionFromSuggestion)

        var edited = RuleDraft(type: .wifiSSID, contextID: home.id)
        model.apply(suggestion(.wifiSSID, ["ssid": "Home"], "Wi-Fi network Home"), to: &edited)
        edited.rows[0]["ssid"] = "Office"
        #expect(edited.description.isEmpty)

        var removed = RuleDraft(type: .wifiSSID, contextID: home.id)
        model.apply(suggestion(.wifiSSID, ["ssid": "Home"], "Wi-Fi network Home"), to: &removed)
        removed.addRow()
        #expect(removed.description.isEmpty)
    }

    @Test("a user-typed description is never cleared or replaced")
    func userDescriptionKept() throws {
        let (_, model) = try makeModel()
        var draft = RuleDraft(type: .wifiSSID, contextID: home.id)
        draft.description = "At home"
        model.apply(suggestion(.wifiSSID, ["ssid": "Home"], "Wi-Fi network Home"), to: &draft)
        #expect(draft.description == "At home")
        draft.addRow()
        draft.rows[1]["ssid"] = "Home-5G"
        draft.removeRow(at: 0)
        #expect(draft.description == "At home")

        // Applying, then typing over the suggested text, makes it the user's.
        var typed = RuleDraft(type: .wifiSSID, contextID: home.id)
        model.apply(suggestion(.wifiSSID, ["ssid": "Home"], "Wi-Fi network Home"), to: &typed)
        typed.description = "Mine"
        #expect(!typed.descriptionFromSuggestion)
        model.apply(suggestion(.wifiSSID, ["ssid": "Office"], "Wi-Fi network Office"), to: &typed)
        #expect(typed.description == "Mine")

        // A type switch keeps a typed description too.
        model.apply(suggestion(.power, ["source": "ac"], "Running on AC power"), to: &typed)
        #expect(typed.description == "Mine")
    }

    @Test("assigning the same rows again does not clear a suggested description")
    func sameRowsKeepDescription() throws {
        let (_, model) = try makeModel()
        var draft = RuleDraft(type: .wifiSSID, contextID: home.id)
        model.apply(suggestion(.wifiSSID, ["ssid": "Home"], "Wi-Fi network Home"), to: &draft)
        // As a SwiftUI binding does when a field is committed unchanged.
        let rows = draft.rows, description = draft.description
        draft.rows = rows
        draft.description = description
        #expect(draft.description == "Wi-Fi network Home")
        #expect(draft.descriptionFromSuggestion)
    }

    // MARK: Summaries and names

    @Test("summaries list every row: one row reads as a sentence, several as a list")
    func summaries() throws {
        let (_, model) = try makeModel()
        #expect(model.summary(type: .wifiSSID, objects: [["ssid": "Home"]]) == "Wi-Fi network is Home")
        #expect(model.summary(type: .wifiSSID, objects: [["ssid": "Home"], ["ssid": "Home-5G"]])
            == "Wi-Fi: Home, Home-5G")
        #expect(model.summary(type: .timeOfDay, objects: [
            ["day": "weekday", "start": "09:00", "end": "12:00"], ["day": "weekday", "start": "13:00", "end": "18:00"],
        ]) == "Time: Weekdays, 09:00–12:00; Weekdays, 13:00–18:00")
        // Blank rows are not listed.
        #expect(model.summary(type: .wifiSSID, objects: [["ssid": "Home"], [:]]) == "Wi-Fi network is Home")
    }

    @Test("app summaries use display names; several apps are listed without a prefix and shortened")
    func appSummaries() async throws {
        let apps = await catalog([("us.zoom.xos", "zoom.us")])
        let (_, model) = try makeModel(applications: apps)
        // The index wins over the stored name; then the stored name; then "Unknown application".
        #expect(model.displayName(of: zoom) == "zoom.us")
        #expect(model.displayName(of: slack) == "Slack")
        #expect(model.displayName(of: ["bundleID": "com.example.gone"]) == ApplicationCatalog.unknownName)

        #expect(model.summary(type: .runningApplication, objects: [slack]) == "Slack is running")
        #expect(model.summary(type: .activeApplication, objects: [slack]) == "Slack is the active application")
        #expect(model.summary(type: .microphoneInUse, objects: [slack]) == "Microphone in use by Slack")
        #expect(model.summary(type: .runningApplication, objects: [zoom, slack]) == "zoom.us, Slack")
        #expect(model.summary(type: .microphoneInUse, objects: [zoom, slack, safari])
            == "zoom.us, Slack +1")
        #expect(model.summary(type: .activeApplication, objects: [zoom, slack, safari, ["bundleID": "x.y"]])
            == "zoom.us, Slack +2")
        #expect(model.rowSummary(type: .microphoneInUse, object: slack) == "Slack")
        #expect(model.rowSummary(type: .wifiSSID, object: ["ssid": "Home"]) == "Home")
    }

    @Test("no editor text shows a bundle ID")
    func noBundleIDsVisible() async throws {
        let apps = await catalog([("com.apple.Safari", "Safari")])
        let microphone = MicrophoneSource(probe: FakeMicrophoneProbe(capturing: nil))
        let ids = MicrophoneSource.videoCallPresetObjects.map { ["bundleID": $0["bundleID"]!] }
        let rules = [
            Rule(type: .microphoneInUse, objects: [zoom, ["bundleID": "com.apple.FaceTime"]], contextID: home.id),
            Rule(type: .runningApplication, objects: [["bundleID": "com.apple.Safari"]], contextID: home.id),
            Rule(type: .activeApplication, objects: [slack, ["bundleID": "com.apple.mail"]], contextID: work.id),
            Rule(type: .microphoneInUse, objects: ids, contextID: work.id),
            // 1.0.0 saved generated summaries that named bundle IDs.
            Rule(type: .runningApplication, objects: [["bundleID": "com.apple.mail"]], contextID: home.id,
                 description: "com.apple.mail is running"),
            Rule(type: .activeApplication, objects: [["bundleID": "com.apple.Safari"]], contextID: home.id,
                 description: "com.apple.Safari is the active application"),
            Rule(type: .microphoneInUse, objects: [["bundleID": "us.zoom.xos"], ["bundleID": "com.apple.FaceTime"]],
                 contextID: home.id, description: "Microphone in use by us.zoom.xos, com.apple.FaceTime"),
        ]
        let (_, model) = try makeModel(rules: rules, sources: [microphone, ContextEvidenceSource()],
                                       applications: apps)
        var texts = model.rows.map(\.description) + model.rows.map(\.typeTitle)
        texts += model.rows.flatMap(\.chips)
        texts += model.rows.map(\.secondaryText)
        texts += model.rows.map(\.targetText)
        texts += model.alerts.flatMap { [$0.title, $0.message] }
        texts += model.rows.compactMap(\.alert).flatMap { [$0.title, $0.message] }
        for rule in rules {
            let draft = try #require(model.draft(for: rule.id))
            texts.append(draft.description)
            texts += draft.rows.map { model.rowSummary(type: draft.type, object: $0) }
            texts.append(model.summary(type: draft.type, objects: draft.rows))
        }
        texts += model.suggestions(for: .microphoneInUse).map(\.description)
        for type in [RuleType.runningApplication, .activeApplication, .microphoneInUse] {
            texts += model.validationIssues(for: draft(type, rows: [[:]])).map(\.message)
            texts += model.validationIssues(for: draft(type, rows: [])).map(\.message)
        }
        for info in RuleTypeInfo.catalog {
            texts.append(info.title)
            for field in info.fields {
                texts.append(field.label)
                if case .text(let placeholder) = field.kind { texts.append(placeholder) }
            }
            texts.append(info.addRowTitle)
        }
        BundleIDVisibility.assertNone(in: texts)
        // The legacy summaries are recognised as generated, so the table shows the current one.
        #expect(model.rows[4].description == "Unknown application is running")
        #expect(model.rows[5].description == "Safari is the active application")
        #expect(try #require(model.draft(for: rules[4].id)).description.isEmpty)
    }

    @Test("1.0.0 app summaries that went stale (app, type or app list changed later) are still treated as generated")
    func staleLegacyApplicationSummaries() async throws {
        let apps = await catalog([("com.apple.Safari", "Safari")])
        let rules = [
            // The app was changed after 1.0.0 generated the description.
            Rule(type: .runningApplication, objects: [slack], contextID: home.id,
                 description: "us.zoom.xos is running"),
            // The type was changed from running to active application.
            Rule(type: .activeApplication, objects: [["bundleID": "com.apple.Safari"]], contextID: home.id,
                 description: "com.apple.mail is running"),
            // The microphone app list was changed.
            Rule(type: .microphoneInUse, objects: [zoom], contextID: home.id,
                 description: "Microphone in use by us.zoom.xos, com.apple.FaceTime"),
            Rule(type: .runningApplication, objects: [zoom], contextID: home.id,
                 description: "com.apple.Safari is the active application"),
            // Descriptions of the user's own are kept, including dotted names on other rule types.
            Rule(type: .runningApplication, objects: [zoom], contextID: home.id, description: "Slack is running"),
            Rule(type: .hostAvailability, objects: [["host": "nas.local"]], contextID: home.id,
                 description: "nas.local is running"),
            Rule(type: .microphoneInUse, objects: [zoom], contextID: home.id, description: "Microphone in use by Zoom"),
        ]
        let (_, model) = try makeModel(rules: rules, applications: apps)
        #expect(model.rows.map(\.description) == [
            "Slack is running", "Safari is the active application", "Microphone in use by Zoom", "Zoom is running",
            "Slack is running", "nas.local is running", "Microphone in use by Zoom",
        ])
        for rule in rules.prefix(4) {
            #expect(try #require(model.draft(for: rule.id)).description.isEmpty)
        }
        for rule in rules.suffix(3) {
            #expect(try #require(model.draft(for: rule.id)).description == rule.description)
        }
        BundleIDVisibility.assertNone(in: model.rows.map(\.description))
    }

    @Test("the editor and the shared rule display helper produce identical text")
    func displayTextDelegation() async throws {
        let apps = await catalog([("us.zoom.xos", "zoom.us")])
        let rules = [
            Rule(type: .microphoneInUse, objects: [zoom, ["bundleID": "com.apple.FaceTime"]],
                 contextID: home.id),
            Rule(type: .wifiSSID, objects: [["ssid": "HomeNet"], ["ssid": "Guest"]], contextID: work.id),
            Rule(type: .contextActive, objects: [["context": work.id.uuidString]], contextID: home.id),
        ]
        let (_, model) = try makeModel(rules: rules, applications: apps)
        let text = RuleDisplayText(applications: apps, tree: ContextTree(contexts: [home, work]))
        for rule in rules {
            #expect(model.summary(type: rule.type, objects: rule.objects)
                    == text.summary(type: rule.type, objects: rule.objects))
            #expect(model.storedDescription(of: rule) == text.storedDescription(of: rule))
            for object in rule.objects {
                #expect(model.rowSummary(type: rule.type, object: object)
                        == text.rowSummary(type: rule.type, object: object))
            }
        }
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

    @Test("rows of several objects summarise every object")
    func rowSummaryOfSeveralObjects() throws {
        let rule = Rule(type: .wifiSSID, objects: [["ssid": "Home"], ["ssid": "Home-5G"]], contextID: home.id)
        // 1.0.0 saved the first object's summary as the description; it is treated as generated.
        let legacy = Rule(type: .wifiSSID, objects: [["ssid": "Home"], ["ssid": "Home-5G"]], contextID: home.id,
                          description: "Wi-Fi network is Home")
        let (_, model) = try makeModel(rules: [rule, legacy])
        #expect(model.rows.map(\.description) == ["Wi-Fi: Home, Home-5G", "Wi-Fi: Home, Home-5G"])
        #expect(try #require(model.draft(for: legacy.id)).description.isEmpty)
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
        draft.rows = [["vendorID": " 0x05ac ", "productID": "  "]]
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

    @Test("access points are compared and saved in normalized form, whatever their case or padding")
    func bssidNormalized() throws {
        let (harness, model) = try makeModel()
        var draft = draft(.wifiBSSID, rows: [[:], ["bssid": " AA:B:0C:dd:EE:ff "]])
        #expect(model.isSelected(suggestion(.wifiBSSID, ["bssid": "aa:0b:0c:dd:ee:ff"]), in: draft))
        let before = draft.rows
        model.apply(suggestion(.wifiBSSID, ["bssid": "aa:0b:0c:dd:ee:ff"]), to: &draft)
        #expect(draft.rows == before)
        draft.rows[0] = ["bssid": "aa:0b:0c:dd:ee:ff"]
        #expect(model.save(draft))
        #expect(harness.coordinator.rules.first?.objects == [["bssid": "aa:0b:0c:dd:ee:ff"]])
    }

    @Test("an empty description stays empty so the table keeps showing the current summary")
    func saveKeepsEmptyDescription() throws {
        let (harness, model) = try makeModel()
        var draft = model.newDraft(contextID: home.id)
        draft.changeType(to: .ipAddress)
        draft.rows = [["network": "10.0.0.0/8"]]
        draft.description = "   "
        #expect(model.save(draft))
        #expect(harness.coordinator.rules.first?.description == "")
        #expect(model.rows.first?.description == "IP address in 10.0.0.0/8")
    }

    @Test("saving stores one object per row: blank rows dropped, duplicates merged, names kept")
    func saveRows() throws {
        let (harness, model) = try makeModel()
        var draft = model.newDraft(contextID: home.id, type: .microphoneInUse)
        draft.rows = [zoom, [:], ["bundleID": " com.tinyspeck.slackmacgap ", "name": "Slack"],
                      ["bundleID": "US.ZOOM.XOS", "name": "zoom.us"]]
        #expect(model.save(draft))
        #expect(harness.coordinator.rules.first?.objects == [zoom, slack])

        var wifi = model.newDraft(contextID: home.id)
        wifi.rows = [["ssid": " Home "], ["ssid": "Home-5G"]]
        #expect(model.save(wifi))
        #expect(harness.coordinator.rules.last?.objects == [["ssid": "Home"], ["ssid": "Home-5G"]])
    }

    @Test("an invalid draft is not saved")
    func saveInvalid() throws {
        let (harness, model) = try makeModel()
        var draft = model.newDraft(contextID: home.id)
        draft.changeType(to: .ipAddress)
        draft.rows = [["network": "nope"]]
        #expect(!model.save(draft))
        var power = model.newDraft(contextID: home.id, type: .power)
        power.rows = [["source": "ac"], ["source": "battery"]]
        #expect(!model.save(power))
        #expect(harness.coordinator.rules.isEmpty)
    }

    @Test("a rule of an unknown type saves its rows unchanged")
    func saveUnknownType() throws {
        let rule = Rule(type: KeyedSource.ruleType, objects: [["key": "a"], [:]], contextID: home.id)
        let (harness, model) = try makeModel(rules: [rule])
        let draft = try #require(model.draft(for: rule.id))
        #expect(model.save(draft))
        #expect(harness.coordinator.rules.first?.objects == [["key": "a"], [:]])
    }

    @Test("saving an existing draft updates the rule in place")
    func saveExisting() throws {
        let rule = Rule(type: .wifiSSID, objects: [["ssid": "HomeNet"]], contextID: home.id, description: "Home")
        let (harness, model) = try makeModel(rules: [rule])
        var draft = try #require(model.draft(for: rule.id))
        draft.rows[0]["ssid"] = "Office"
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

    @Test("a picked application fills the focused blank row, else the first blank one, else is appended")
    func addApplicationFillsOrAppends() throws {
        let (_, model) = try makeModel()
        var rules = draft(.microphoneInUse, rows: [zoom, [:], [:]])
        model.addApplication(slack, to: &rules, focusedRow: 2)
        #expect(rules.rows == [zoom, [:], slack])

        model.addApplication(["bundleID": "com.apple.Safari", "name": "Safari"], to: &rules, focusedRow: 0)
        #expect(rules.rows == [zoom, ["bundleID": "com.apple.Safari", "name": "Safari"], slack])

        let mail = ["bundleID": "com.apple.mail", "name": "Mail"]
        model.addApplication(mail, to: &rules, focusedRow: nil)
        #expect(rules.rows.last == mail)
        #expect(rules.rows.count == 4)
    }

    @Test("a picked application already in the list (case-insensitive bundle ID) is not added again")
    func addApplicationSkipsDuplicates() throws {
        let (_, model) = try makeModel()
        var rules = draft(.runningApplication, rows: [zoom, [:]])
        rules.description = ""
        model.addApplication(["bundleID": "US.ZOOM.XOS", "name": "zoom.us"], to: &rules, focusedRow: 1)
        #expect(rules.rows == [zoom, [:]])
        // A picked app never sets a suggested description.
        model.addApplication(slack, to: &rules, focusedRow: 1)
        #expect(rules.rows == [zoom, slack])
        #expect(rules.description.isEmpty)
        #expect(!rules.descriptionFromSuggestion)
    }

    // MARK: Rule cards

    @Test("chips name each object in row order: display names, never bundle IDs; blank objects skipped")
    func rowChips() async throws {
        let apps = await catalog([("us.zoom.xos", "zoom.us")])
        let rules = [
            Rule(type: .wifiSSID, objects: [["ssid": "HomeNet"], [:], ["ssid": "HomeNet-5G"]], contextID: home.id),
            Rule(type: .microphoneInUse, objects: [zoom, slack, ["bundleID": "com.example.gone"]], contextID: work.id),
            Rule(type: .timeOfDay, objects: [["day": "weekday", "start": "09:00", "end": "12:00"]], contextID: work.id),
            Rule(type: .monitor, objects: [["name": "DELL U2723QE"], ["id": "4268:16620:0"]], contextID: work.id),
            Rule(type: .ipAddress, objects: [["network": "10.20.0.0/16"]], contextID: work.id),
            Rule(type: .power, objects: [["source": "battery"]], contextID: home.id),
            Rule(type: .contextActive, objects: [["context": work.id.uuidString]], contextID: home.id),
        ]
        let (_, model) = try makeModel(rules: rules, applications: apps)
        #expect(model.rows.map(\.chips) == [
            ["HomeNet", "HomeNet-5G"],
            ["zoom.us", "Slack", ApplicationCatalog.unknownName],
            ["Weekdays 09:00–12:00"],
            ["DELL U2723QE", "4268:16620:0"],
            ["10.20.0.0/16"],
            ["Battery"],
            ["Work"],
        ])
    }

    @Test("the status badge names the match state; a disabled rule reads Off")
    func statusBadges() throws {
        let keyed = KeyedSource()
        keyed.matchingKeys = ["a"]
        let rules = [
            Rule(type: KeyedSource.ruleType, objects: [["key": "a"]], contextID: home.id),
            Rule(type: KeyedSource.ruleType, objects: [["key": "b"]], contextID: home.id),
            Rule(type: KeyedSource.ruleType, objects: [[:]], contextID: home.id),
            Rule(type: KeyedSource.ruleType, objects: [["key": "a"]], contextID: home.id, enabled: false),
        ]
        let (_, model) = try makeModel(rules: rules, sources: [keyed, ContextEvidenceSource()])
        #expect(model.rows.map(\.matchState) == [.matching, .notMatching, .unknown, .disabled])
        #expect(model.rows.map(\.statusBadge) == ["Matching", "Idle", "Unknown", "Off"])
    }

    @Test("the target text names the context and confidence; the secondary text the type and negation")
    func targetAndSecondaryText() throws {
        let rules = [
            Rule(type: .wifiSSID, objects: [["ssid": "HomeNet"]], contextID: home.id, confidence: 0.9),
            Rule(type: .power, objects: [["source": "ac"]], contextID: work.id, confidence: 0.555, negate: true),
            Rule(type: .wifiSSID, objects: [["ssid": "Gone"]], contextID: UUID(), confidence: 0.5),
        ]
        let (_, model) = try makeModel(rules: rules)
        #expect(model.rows.map(\.targetText) == ["→ Home · 90%", "→ Work · 56%", "→ Unknown context · 50%"])
        #expect(model.rows.map(\.secondaryText) == ["Wi-Fi network", "Power source · negated", "Wi-Fi network"])
    }

    @Test("the accessibility label combines type, items, context, confidence and status")
    func cardAccessibilityLabel() throws {
        let keyed = KeyedSource()
        keyed.matchingKeys = ["a"]
        let rules = [
            Rule(type: KeyedSource.ruleType, objects: [["key": "a"], ["key": "b"]], contextID: home.id, confidence: 0.9),
            Rule(type: KeyedSource.ruleType, objects: [[:]], contextID: work.id, confidence: 0.5, negate: true, enabled: false),
        ]
        let (_, model) = try makeModel(rules: rules, sources: [keyed, ContextEvidenceSource()])
        let title = try #require(model.rows.first?.typeTitle)
        let labels = model.rows.map(\.accessibilityLabel)
        #expect(labels == [
            "\(title), key=a, key=b, points to Home, confidence 90%, Matching",
            "\(title) · negated, points to Work, confidence 50%, Off",
        ])
    }

    @Test("a description the user wrote is the card title, with the type title underneath")
    func cardTitleFromDescription() throws {
        let rules = [
            Rule(type: .wifiSSID, objects: [["ssid": "HomeNet"]], contextID: home.id, confidence: 0.9,
                 description: "Living room"),
            Rule(type: .wifiSSID, objects: [["ssid": "HomeNet"]], contextID: home.id, confidence: 0.9),
            Rule(type: .power, objects: [["source": "ac"]], contextID: work.id, confidence: 0.5,
                 description: "Desk charger", negate: true),
            // The generated summary saved as the description is not the user's own text.
            Rule(type: .wifiSSID, objects: [["ssid": "HomeNet"], ["ssid": "Guest"]], contextID: home.id,
                 confidence: 0.9, description: "Wi-Fi: HomeNet, Guest"),
        ]
        let (_, model) = try makeModel(rules: rules)
        #expect(model.rows.map(\.title) == ["Living room", "Wi-Fi network", "Desk charger", "Wi-Fi network"])
        #expect(model.rows.map(\.subtitleText) == [
            "Wi-Fi network → Home · 90%",
            "→ Home · 90%",
            "Power source · negated → Work · 50%",
            "→ Home · 90%",
        ])
    }

    @Test("the accessibility label starts with the user's description, then the type title")
    func cardAccessibilityLabelWithDescription() throws {
        let rules = [Rule(type: .wifiSSID, objects: [["ssid": "HomeNet"]], contextID: home.id, confidence: 0.9,
                          description: "Living room", enabled: false)]
        let (_, model) = try makeModel(rules: rules)
        #expect(model.rows.first?.accessibilityLabel
                == "Living room, Wi-Fi network, HomeNet, points to Home, confidence 90%, Off")
    }

    @Test("rule chips keep only the first line and cut long text at 40 characters with an ellipsis")
    func chipsShortened() throws {
        let long = String(repeating: "a", count: 45)
        let rules = [
            Rule(type: .shellScript, objects: [["command": "  ping -c1 intranet\n  echo done"]], contextID: home.id),
            Rule(type: .hostAvailability, objects: [["host": long]], contextID: home.id),
            Rule(type: .hostAvailability, objects: [["host": String(repeating: "b", count: 40)]], contextID: home.id),
        ]
        let (_, model) = try makeModel(rules: rules)
        #expect(model.rows.map(\.chips) == [
            ["ping -c1 intranet"],
            [String(repeating: "a", count: 40) + "…"],
            [String(repeating: "b", count: 40)],
        ])
    }

    @Test("a time range whose start equals its end covers the whole day and reads 'all day' on its chip")
    func allDayTimeChip() throws {
        let rules = [Rule(type: .timeOfDay,
                          objects: [["day": "weekend", "start": "00:00", "end": "00:00"],
                                    ["day": "weekday", "start": "09:00", "end": "12:00"]],
                          contextID: home.id)]
        let (_, model) = try makeModel(rules: rules)
        let weekends = try #require(RuleTypeInfo.dayChoices.first { $0.value == "weekend" }).title
        #expect(model.rows.first?.chips == ["\(weekends) · all day", "Weekdays 09:00–12:00"])
    }

    @Test("the enable switch is labelled with the card title")
    func enabledSwitchLabel() throws {
        let (_, model) = try makeModel(rules: [Rule(type: KeyedSource.ruleType, objects: [["key": "a"]],
                                                    contextID: home.id, description: "Desk")])
        #expect(model.rows.first?.enabledSwitchLabel == "Desk enabled")
    }

    @Test("an empty description field shows the generated summary as its placeholder")
    func descriptionPlaceholder() throws {
        let (_, model) = try makeModel()
        let objects = [["ssid": "HomeNet"]]
        #expect(model.descriptionPlaceholder(type: .wifiSSID, objects: objects)
                == "Shown as “\(model.summary(type: .wifiSSID, objects: objects))”")
        #expect(model.descriptionPlaceholder(type: .wifiSSID, objects: objects).contains("HomeNet"))
    }

    @Test("the editor's confidence ring is read as a whole percent", arguments: [
        (0.9, "Confidence 90 percent"), (0.0, "Confidence 0 percent"), (1.0, "Confidence 100 percent"),
    ])
    func confidenceAccessibilityLabel(confidence: Double, expected: String) {
        var draft = draft(.wifiSSID, ["ssid": "HomeNet"])
        draft.confidence = confidence
        #expect(draft.confidenceAccessibilityLabel == expected)
    }

    @Test("an app tile's remove button names the app; the placeholder has none")
    func applicationTileRemoveLabel() {
        #expect(ApplicationTile(id: UUID(), title: "Zoom", url: nil).removeLabel == "Remove Zoom")
        #expect(ApplicationTile(id: UUID(), title: nil, url: nil).removeLabel == nil)
    }

    // MARK: Application tiles

    @Test("app tiles follow the draft rows: names and icon locations; a blank row is the placeholder")
    func applicationTiles() async throws {
        let apps = await catalog([("us.zoom.xos", "zoom.us")])
        let (_, model) = try makeModel(applications: apps)
        let rules = draft(.microphoneInUse, rows: [zoom, [:], ["bundleID": "com.example.gone"], ["name": "No ID"]])
        let tiles = model.applicationTiles(in: rules)
        #expect(tiles.map(\.id) == rules.rowIDs)
        #expect(tiles.map(\.title) == ["zoom.us", nil, ApplicationCatalog.unknownName, nil])
        #expect(tiles.map(\.isPlaceholder) == [false, true, false, true])
        #expect(tiles.first?.url?.lastPathComponent == "zoom.us.app")
        #expect(tiles.dropFirst().allSatisfy { $0.url == nil })
        BundleIDVisibility.assertNone(in: tiles.compactMap(\.title))
    }

    @Test("types without an application field have no app tiles")
    func applicationTilesOtherTypes() throws {
        let (_, model) = try makeModel()
        #expect(model.applicationTiles(in: draft(.wifiSSID, ["ssid": "HomeNet"])).isEmpty)
    }

    @Test("app issues are listed once each, the row-list issue last")
    func applicationIssuesDeduplicated() throws {
        let (_, model) = try makeModel()
        let blanks = draft(.runningApplication, rows: [[:], [:]])
        let rowIssue = try #require(model.visibleIssues(row: 0, in: blanks, showingAll: true).first)
        #expect(model.applicationIssues(in: blanks, showingAll: true) == [rowIssue])
        #expect(model.applicationIssues(in: blanks, showingAll: false).isEmpty)

        let none = draft(.runningApplication, rows: [])
        let listIssue = try #require(model.visibleIssue(for: RuleValidationIssue.rowsField, row: nil, in: none,
                                                        showingAll: false))
        #expect(model.applicationIssues(in: none, showingAll: false) == [listIssue])
        #expect(model.applicationIssues(in: draft(.runningApplication, rows: [zoom]), showingAll: true).isEmpty)
    }

    @Test("every rule type has an SF Symbol; rows carry it, unknown types a generic one")
    func systemImages() throws {
        for info in RuleTypeInfo.catalog {
            #expect(info.systemImage.isEmpty == false)
            #expect(NSImage(systemSymbolName: info.systemImage, accessibilityDescription: nil) != nil,
                    "\(info.type.rawValue): \(info.systemImage)")
        }
        #expect(Set(RuleTypeInfo.catalog.map(\.systemImage)).count == RuleTypeInfo.catalog.count)
        #expect(NSImage(systemSymbolName: RuleTypeInfo.fallbackSystemImage, accessibilityDescription: nil) != nil)
        let rules = [
            Rule(type: .wifiSSID, objects: [["ssid": "HomeNet"]], contextID: home.id),
            Rule(type: "future-type", objects: [["x": "1"]], contextID: home.id),
        ]
        let (_, model) = try makeModel(rules: rules)
        let wifiImage = try #require(RuleTypeInfo.info(for: .wifiSSID)).systemImage
        #expect(model.rows.map(\.systemImage) == [wifiImage, RuleTypeInfo.fallbackSystemImage])
    }

    @Test("filtering matches description, type title, context name and chips, ignoring case and diacritics")
    func filteredRows() throws {
        let cafe = ContextItem(name: "Café", iconColor: .orange)
        let rules = [
            Rule(type: .wifiSSID, objects: [["ssid": "HomeNet"]], contextID: home.id, description: "Living room"),
            Rule(type: .power, objects: [["source": "battery"]], contextID: work.id),
            Rule(type: .ipAddress, objects: [["network": "10.0.0.0/8"]], contextID: cafe.id),
        ]
        let harness = try RuleHarness(contexts: [home, work, cafe], rules: rules,
                                      sources: [KeyedSource(), ContextEvidenceSource()])
        let model = RuleEditorModel(coordinator: harness.coordinator)
        let ids = { (query: String) in model.filteredRows(query: query).map(\.id) }
        #expect(ids("LIVING") == [rules[0].id])
        #expect(ids("power SOURCE") == [rules[1].id])
        #expect(ids("cafe") == [rules[2].id])
        #expect(ids("  homenet ") == [rules[0].id])
        // "work" hits the Work context and the "Wi-Fi network" type title.
        #expect(ids("work") == [rules[0].id, rules[1].id])
    }

    @Test("a blank query lists every row; a query without hits lists none")
    func filteredRowsBlankAndNoHits() throws {
        let rules = [
            Rule(type: .wifiSSID, objects: [["ssid": "HomeNet"]], contextID: home.id),
            Rule(type: .power, objects: [["source": "ac"]], contextID: work.id),
        ]
        let (_, model) = try makeModel(rules: rules)
        #expect(model.filteredRows(query: "") == model.rows)
        #expect(model.filteredRows(query: "   ") == model.rows)
        #expect(model.filteredRows(query: "zzz-no-such-rule").isEmpty)
    }

    @Test("the header counts all rules and the matching ones")
    func headerText() throws {
        let keyed = KeyedSource()
        keyed.matchingKeys = ["a"]
        let matching = Rule(type: KeyedSource.ruleType, objects: [["key": "a"]], contextID: home.id)
        let idle = Rule(type: KeyedSource.ruleType, objects: [["key": "b"]], contextID: home.id)
        let off = Rule(type: KeyedSource.ruleType, objects: [["key": "a"]], contextID: home.id, enabled: false)
        let sources: [any EvidenceSource] = [keyed, ContextEvidenceSource()]
        let templates: [Rule] = [matching, idle, off, matching, idle, idle]
        let copies: [Rule] = templates.map { (rule: Rule) -> Rule in
            Rule(type: rule.type, objects: rule.objects, contextID: rule.contextID, enabled: rule.enabled)
        }
        let (_, six) = try makeModel(rules: copies, sources: sources)
        #expect(six.headerText == "6 rules · 2 matching")
        let (_, one) = try makeModel(rules: [idle], sources: sources)
        #expect(one.headerText == "1 rule · 0 matching")
    }

    @Test("an empty rule list has no rows, no hits and a zero header")
    func emptyRuleList() throws {
        let (_, model) = try makeModel()
        #expect(model.rows.isEmpty)
        #expect(model.filteredRows(query: "").isEmpty)
        #expect(model.filteredRows(query: "home").isEmpty)
        #expect(model.headerText == "0 rules · 0 matching")
    }
}
