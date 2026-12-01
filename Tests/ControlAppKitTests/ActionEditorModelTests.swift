import AppKit
import Foundation
import Testing
@testable import ControlAppKit

/// A coordinator with every built-in action handler wired to fakes (plus the recording handler), the given
/// sources and a temp config dir.
@MainActor
private final class ActionHarness {
    let directory: URL
    let coordinator: ControlAppCoordinator
    let actuator: FakeSystemActuator
    let systemActuator = FakeSystemControlActuator()
    let runner: FakeCommandRunner
    let recorder = RecordingActionHandler()

    init(
        contexts: [ContextItem], actions: [ActionItem] = [], sources: [any EvidenceSource] = [],
        actuatorError: ActionError? = nil, runnerResults: [String: CommandResult] = [:],
        applications: ApplicationCatalog = .empty()
    ) throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ActionEditorModelTests-\(UUID().uuidString)", isDirectory: true)
        actuator = FakeSystemActuator(failingWith: actuatorError)
        runner = FakeCommandRunner(results: runnerResults)
        var settings = Settings()
        settings.switchSmoothing = false
        settings.enabledSources = Set(sources.map(\.id))
        let store = ConfigStore(directory: directory)
        try store.save(Configuration(contexts: contexts, rules: [], actions: actions, settings: settings))
        var performer = ActionPerformer.standard(actuator: actuator, runner: runner, systemActuator: systemActuator,
                                                 applicationName: applications.nameResolver)
        performer.register(recorder)
        coordinator = ControlAppCoordinator(
            store: store,
            registry: SourceRegistry(sources: sources),
            performer: performer,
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

@Suite("ActionEditorModel")
@MainActor
struct ActionEditorModelTests {
    let home = ContextItem(name: "Home", iconColor: .blue)
    let work = ContextItem(name: "Work", iconColor: .purple)

    private func makeModel(
        actions: [ActionItem] = [], sources: [any EvidenceSource] = [],
        actuatorError: ActionError? = nil, runnerResults: [String: CommandResult] = [:],
        applications: ApplicationCatalog = .empty()
    ) throws -> (ActionHarness, ActionEditorModel) {
        let harness = try ActionHarness(contexts: [home, work], actions: actions, sources: sources,
                                        actuatorError: actuatorError, runnerResults: runnerResults,
                                        applications: applications)
        return (harness, ActionEditorModel(coordinator: harness.coordinator))
    }

    private func draft(_ type: ActionType, _ parameter: [String: String], context: UUID? = nil) -> ActionDraft {
        var draft = ActionDraft(type: type, contextID: context ?? home.id)
        draft.parameter = parameter
        return draft
    }

    private func draft(_ type: ActionType, rows: [[String: String]], context: UUID? = nil) -> ActionDraft {
        ActionDraft(type: type, rows: rows, contextID: context ?? home.id)
    }

    /// A catalog whose index holds `apps` (bundle ID, name).
    private func catalog(_ apps: [(String, String)]) async -> ApplicationCatalog {
        let installed = apps.map {
            InstalledApplication(bundleID: $0.0, name: $0.1, url: URL(fileURLWithPath: "/Applications/\($0.1).app"))
        }
        let catalog = ApplicationCatalog(enumerator: FixedApplicationEnumerator(installed),
                                         lookup: FixedApplicationLookup())
        await catalog.refresh()
        return catalog
    }

    let zoom = ["bundleID": "us.zoom.xos", "name": "zoom.us"]
    let slack = ["bundleID": "com.tinyspeck.slackmacgap", "name": "Slack"]
    let mail = ["bundleID": "com.apple.mail", "name": "Mail"]

    private func issueFields(_ model: ActionEditorModel, _ draft: ActionDraft) -> Set<String> {
        Set(model.validationIssues(for: draft).map(\.field))
    }

    // MARK: Drafts

    @Test("a new draft fires on arrival without delay, is enabled and targets the given context")
    func newDraftDefaults() throws {
        let (_, model) = try makeModel()
        let draft = model.newDraft(contextID: work.id)
        #expect(draft.isNew)
        #expect(draft.when == .arrival)
        #expect(draft.delay == 0)
        #expect(draft.enabled)
        #expect(draft.contextID == work.id)
        #expect(draft.description.isEmpty)
        #expect(draft.type == .openApplication)
    }

    @Test("a new draft without a usable context falls back to the first context")
    func newDraftFallbackContext() throws {
        let (_, model) = try makeModel()
        #expect(model.newDraft(contextID: nil).contextID == home.id)
        #expect(model.newDraft(contextID: UUID()).contextID == home.id)
    }

    @Test("choice types start with their default parameters; changing type resets parameters")
    func typeDefaults() {
        #expect(ActionDraft(type: .mute, contextID: nil).parameter == ["state": "on"])
        #expect(ActionDraft(type: .wifiPower, contextID: nil).parameter == ["state": "on"])
        var draft = ActionDraft(type: .openURL, contextID: nil)
        draft.parameter = ["url": "https://example.com"]
        draft.changeType(to: .mute)
        #expect(draft.type == .mute)
        #expect(draft.parameter == ["state": "on"])
        draft.parameter["state"] = "toggle"
        draft.changeType(to: .mute)
        #expect(draft.parameter == ["state": "toggle"])
    }

    @Test("row IDs stay one per row and follow their rows through every change")
    func rowIDsFollowRows() throws {
        let (_, model) = try makeModel()
        var draft = draft(.openApplication, rows: [zoom, slack, mail])
        #expect(draft.rowIDs.count == 3)
        #expect(Set(draft.rowIDs).count == 3)
        let ids = draft.rowIDs

        draft.removeRow(at: 1)
        #expect(draft.rowIDs == [ids[0], ids[2]])
        #expect(draft.index(ofRow: ids[1]) == nil)
        #expect(draft.index(ofRow: ids[2]) == 1)
        draft.addRow()
        #expect(draft.rowIDs.count == 3)
        #expect(Array(draft.rowIDs.prefix(2)) == [ids[0], ids[2]])
        let added = draft.rowIDs
        model.addApplication(slack, to: &draft, focusedRow: 2)
        #expect(draft.rowIDs == added)
        model.addApplication(["bundleID": "com.example.app", "name": "App"], to: &draft, focusedRow: nil)
        #expect(draft.rowIDs.count == 4)
        #expect(Array(draft.rowIDs.prefix(3)) == added)

        let before = draft.rowIDs
        draft.changeType(to: .openURL)
        #expect(draft.rowIDs.count == 1)
        #expect(!before.contains(draft.rowIDs[0]))
        draft.rows = []
        draft.parameter = ["url": "https://example.com"]
        #expect(draft.rowIDs.count == 1)
    }

    @Test("editing an action copies all of its fields into the draft")
    func draftForExisting() throws {
        let action = ActionItem(type: .openURL, objects: [["url": "https://example.com"]], contextID: work.id,
                                when: .departure, delay: 3, enabled: false, description: "Docs")
        let (_, model) = try makeModel(actions: [action])
        let draft = try #require(model.draft(for: action.id))
        #expect(draft.id == action.id)
        #expect(!draft.isNew)
        #expect(draft.type == .openURL)
        #expect(draft.parameter == ["url": "https://example.com"])
        #expect(draft.contextID == work.id)
        #expect(draft.when == .departure)
        #expect(draft.delay == 3)
        #expect(!draft.enabled)
        #expect(draft.description == "Docs")
        #expect(model.draft(for: UUID()) == nil)
    }

    // MARK: Catalog

    @Test("the catalog covers every built-in action type with its parameter keys")
    func catalogCoversBuiltIns() {
        let types = ActionPerformer.standard(actuator: FakeSystemActuator(), runner: FakeCommandRunner(),
                                             systemActuator: FakeSystemControlActuator()).registeredTypes
        #expect(ActionTypeInfo.catalog.map(\.type) == types)
        let keys = { (type: ActionType) in ActionTypeInfo.info(for: type)?.fields.map(\.key) ?? [] }
        #expect(keys(.openApplication) == ["bundleID"])
        #expect(keys(.quitApplication) == ["bundleID"])
        #expect(keys(.openURL) == ["url"])
        #expect(keys(.shellScript) == ["command", "timeout"])
        #expect(keys(.appleScript) == ["script", "timeout"])
        #expect(keys(.pauseMusic) == [])
        #expect(ActionTypeInfo.info(for: .pauseMusic)?.title == "Pause music")
        #expect(ActionTypeInfo.info(for: .pauseMusic)?.systemImage == "pause.circle")
        #expect(keys(.speak) == ["text"])
        #expect(keys(.mute) == ["state"])
        #expect(keys(.notification) == ["title", "body"])
        #expect(keys(.desktopBackground) == ["path"])
        #expect(keys(.wifiPower) == ["state"])
    }

    @Test("available types are the catalog types the performer can run")
    func availableTypes() throws {
        let (_, model) = try makeModel()
        #expect(model.availableTypes.map(\.type) == ActionTypeInfo.catalog.map(\.type))
    }

    // MARK: Validation

    @Test("valid drafts of every type pass")
    func validDrafts() throws {
        let (_, model) = try makeModel()
        let valid: [(ActionType, [String: String])] = [
            (.openApplication, ["bundleID": "com.apple.Safari"]),
            (.quitApplication, ["bundleID": "com.apple.Safari"]),
            (.openURL, ["url": "https://example.com"]),
            (.shellScript, ["command": "echo hi"]),
            (.shellScript, ["command": "echo hi", "timeout": "10"]),
            (.appleScript, ["script": "beep"]),
            (.appleScript, ["script": "beep", "timeout": "30"]),
            (.speak, ["text": "Hello"]),
            (.mute, ["state": "toggle"]),
            (.notification, ["title": "Hi"]),
            (.notification, ["title": "Hi", "body": "There"]),
            (.desktopBackground, ["path": "~/Pictures/a.jpg"]),
            (.wifiPower, ["state": "off"]),
            (.pauseMusic, [:]),
        ]
        for (type, parameter) in valid {
            #expect(model.isValid(draft(type, parameter)), "\(type.rawValue) \(parameter)")
        }
    }

    @Test("required parameters must not be blank")
    func requiredParameters() throws {
        let (_, model) = try makeModel()
        #expect(issueFields(model, draft(.openApplication, ["bundleID": "  "])) == [ActionValidationIssue.rowsField])
        #expect(issueFields(model, draft(.quitApplication, [:])) == [ActionValidationIssue.rowsField])
        #expect(issueFields(model, draft(.shellScript, ["command": ""])) == ["command"])
        #expect(issueFields(model, draft(.appleScript, [:])) == ["script"])
        #expect(issueFields(model, draft(.speak, ["text": "\n"])) == ["text"])
        #expect(issueFields(model, draft(.notification, ["body": "x"])) == ["title"])
    }

    @Test("parameter formats are checked by the action handlers")
    func parameterFormats() throws {
        let (_, model) = try makeModel()
        #expect(issueFields(model, draft(.openURL, ["url": "example.com"])) == ["url"])
        #expect(issueFields(model, draft(.shellScript, ["command": "ls", "timeout": "0"])) == ["timeout"])
        #expect(issueFields(model, draft(.shellScript, ["command": "ls", "timeout": "abc"])) == ["timeout"])
        #expect(issueFields(model, draft(.shellScript, ["command": "ls", "timeout": "3600"])).isEmpty)
        #expect(issueFields(model, draft(.shellScript, ["command": "ls", "timeout": "3601"])) == ["timeout"])
        #expect(issueFields(model, draft(.appleScript, ["script": "beep", "timeout": "1e19"])) == ["timeout"])
        #expect(issueFields(model, draft(.mute, ["state": "loud"])) == ["state"])
        #expect(issueFields(model, draft(.wifiPower, ["state": "toggle"])) == ["state"])
        #expect(issueFields(model, draft(.desktopBackground, ["path": "relative.jpg"])) == ["path"])
        #expect(issueFields(model, draft(.desktopBackground, ["path": "/Users/me/Pictures/"])) == ["path"])
        let message = try #require(model.issue(for: "url", in: draft(.openURL, ["url": "example.com"])))
        #expect(message.contains("https://"))
    }

    @Test("context must be chosen and exist")
    func contextValidation() throws {
        let (_, model) = try makeModel()
        var noContext = draft(.speak, ["text": "Hi"])
        noContext.contextID = nil
        #expect(issueFields(model, noContext) == [ActionValidationIssue.contextField])
        #expect(issueFields(model, draft(.speak, ["text": "Hi"], context: UUID())) == [ActionValidationIssue.contextField])
    }

    @Test("delay must be between 0 and one hour")
    func delayValidation() throws {
        let (_, model) = try makeModel()
        var item = draft(.speak, ["text": "Hi"])
        item.delay = -1
        #expect(issueFields(model, item) == [ActionValidationIssue.delayField])
        item.delay = .infinity
        #expect(issueFields(model, item) == [ActionValidationIssue.delayField])
        item.delay = 3601
        #expect(issueFields(model, item) == [ActionValidationIssue.delayField])
        item.delay = 3600
        #expect(model.isValid(item))
    }

    @Test("types without a registered handler are reported on the type field")
    func unknownType() throws {
        let (_, model) = try makeModel()
        #expect(issueFields(model, draft("teleport", [:])) == [ActionValidationIssue.typeField])
    }

    // MARK: Save / remove / toggle

    @Test("saving a new draft trims parameters, drops empty optional ones, summarises an empty description and selects it")
    func saveNew() throws {
        let (harness, model) = try makeModel()
        var item = draft(.shellScript, ["command": "  say hi  ", "timeout": " "], context: work.id)
        item.when = .both
        item.delay = 2
        #expect(model.save(item))
        let saved = try #require(harness.coordinator.actions.first)
        #expect(saved.objects == [["command": "say hi"]])
        #expect(saved.contextID == work.id)
        #expect(saved.when == .both)
        #expect(saved.delay == 2)
        #expect(saved.description == "Run say hi")
        #expect(model.selectedID == saved.id)
        #expect(model.errorMessage == nil)
    }

    @Test("an invalid draft is not saved")
    func saveInvalid() throws {
        let (harness, model) = try makeModel()
        #expect(!model.save(draft(.openURL, ["url": ""])))
        #expect(harness.coordinator.actions.isEmpty)
    }

    @Test("saving an existing draft updates it in place")
    func saveExisting() throws {
        let action = ActionItem(type: .speak, objects: [["text": "Hi"]], contextID: home.id, description: "Greet")
        let (harness, model) = try makeModel(actions: [action])
        var edited = try #require(model.draft(for: action.id))
        edited.parameter["text"] = "Bye"
        edited.when = .departure
        #expect(model.save(edited))
        #expect(harness.coordinator.actions.count == 1)
        #expect(harness.coordinator.actions[0].objects == [["text": "Bye"]])
        #expect(harness.coordinator.actions[0].when == .departure)
        #expect(harness.coordinator.actions[0].description == "Greet")
    }

    @Test("saving an action that was removed meanwhile reports an error")
    func saveRemoved() throws {
        let action = ActionItem(type: .speak, objects: [["text": "Hi"]], contextID: home.id)
        let (harness, model) = try makeModel(actions: [action])
        let edited = try #require(model.draft(for: action.id))
        harness.coordinator.removeAction(action.id)
        #expect(!model.save(edited))
        #expect(model.errorMessage == "The action no longer exists.")
    }

    @Test("the selection is cleared when the selected action is removed with its context")
    func selectionClearedByCascadeRemoval() throws {
        let action = ActionItem(type: .speak, objects: [["text": "A"]], contextID: home.id)
        let (harness, model) = try makeModel(actions: [action])
        model.selectedID = action.id
        #expect(model.selectedID == action.id)
        harness.coordinator.removeContext(home.id)
        #expect(model.selectedID == nil)
    }

    @Test("remove deletes the action and clears the selection; setEnabled toggles it")
    func removeAndToggle() throws {
        let first = ActionItem(type: .speak, objects: [["text": "A"]], contextID: home.id)
        let second = ActionItem(type: .speak, objects: [["text": "B"]], contextID: home.id)
        let (harness, model) = try makeModel(actions: [first, second])
        model.setEnabled(false, for: second.id)
        #expect(harness.coordinator.actions.first { $0.id == second.id }?.enabled == false)
        model.selectedID = first.id
        model.remove(first.id)
        #expect(harness.coordinator.actions.map(\.id) == [second.id])
        #expect(model.selectedID == nil)
    }

    // MARK: Rows

    @Test("rows show description or summary, type, context, when and delay")
    func rows() throws {
        let actions = [
            ActionItem(type: .openApplication, objects: [["bundleID": "com.apple.Safari"]], contextID: work.id,
                       when: .arrival, description: "Open Safari"),
            ActionItem(type: .mute, objects: [["state": "on"]], contextID: home.id, when: .departure, delay: 2.5),
            ActionItem(type: .wifiPower, objects: [["state": "off"]], contextID: home.id, when: .both, delay: 90,
                       enabled: false),
        ]
        let (_, model) = try makeModel(actions: actions)
        let rows = model.rows
        #expect(rows.map(\.description) == ["Open Safari", "Mute sound", "Turn Wi-Fi off"])
        #expect(rows.map(\.typeTitle) == ["Open application", "Mute", "Wi-Fi power"])
        #expect(rows.map(\.contextName) == ["Work", "Home", "Home"])
        #expect(rows.map(\.contextColor) == [.purple, .blue, .blue])
        #expect(rows.map(\.when) == [.arrival, .departure, .both])
        #expect(rows.map(\.delayText) == ["None", "2.5 s", "1 min 30 s"])
        #expect(rows.map(\.enabled) == [true, true, false])
    }

    @Test("summaries describe each built-in type")
    func summaries() throws {
        let (_, model) = try makeModel()
        #expect(model.summary(type: .openApplication, parameter: ["bundleID": "com.apple.Safari", "name": "Safari"])
                == "Open Safari")
        #expect(model.summary(type: .quitApplication, parameter: ["bundleID": "com.apple.Safari"])
                == "Quit Unknown application")
        #expect(model.summary(type: .openURL, parameter: ["url": "https://x.io"]) == "Open https://x.io")
        #expect(model.summary(type: .appleScript, parameter: ["script": "beep"]) == "Run AppleScript")
        #expect(model.summary(type: .pauseMusic, parameter: [:]) == "Pause music")
        #expect(model.summary(type: .speak, parameter: ["text": "Hello"]) == "Say “Hello”")
        #expect(model.summary(type: .mute, parameter: ["state": "off"]) == "Unmute sound")
        #expect(model.summary(type: .mute, parameter: ["state": "toggle"]) == "Toggle mute")
        #expect(model.summary(type: .notification, parameter: ["title": "Hi"]) == "Notify “Hi”")
        #expect(model.summary(type: .desktopBackground, parameter: ["path": "/a/b/Home.heic"])
                == "Desktop picture Home.heic")
        #expect(model.summary(type: .wifiPower, parameter: ["state": "on"]) == "Turn Wi-Fi on")
    }

    @Test("delay text formats seconds and minutes")
    func delayText() {
        #expect(ActionEditorModel.delayText(0) == "None")
        #expect(ActionEditorModel.delayText(5) == "5 s")
        #expect(ActionEditorModel.delayText(60) == "1 min")
        #expect(ActionEditorModel.delayText(125) == "2 min 5 s")
    }

    @Test("delay text of a delay no action can have is a fixed text")
    func delayTextOfInvalidDelay() {
        // Possible only in a hand-edited file; 1e19 does not fit an Int.
        #expect(ActionEditorModel.delayText(1e19) == "Invalid")
        #expect(ActionEditorModel.delayText(.infinity) == "Invalid")
        #expect(ActionEditorModel.delayText(.nan) == "Invalid")
        #expect(ActionEditorModel.delayText(-1) == "Invalid")
        #expect(ActionEditorModel.delayText(ActionItem.maximumDelay + 1) == "Invalid")
        // Longer than the editor allows, but legal in a file.
        #expect(ActionEditorModel.delayText(7200) == "120 min")
        #expect(ActionEditorModel.delayText(ActionItem.maximumDelay) == "1440 min")
    }

    // MARK: Suggestions

    @Test("bundle ID suggestions come from the running application source")
    func applicationSuggestions() async throws {
        let probe = FakeWorkspaceProbe(running: [
            RunningApp(bundleID: "com.apple.mail", name: "Mail"),
            RunningApp(bundleID: "com.apple.Safari", name: "Safari"),
            RunningApp(bundleID: "com.example.agent", name: "Agent", isRegular: false),
        ])
        let source = RunningApplicationSource(probe: probe)
        await source.refresh()
        let (_, model) = try makeModel(sources: [source])
        #expect(model.applicationSuggestions == [
            ActionAppSuggestion(bundleID: "com.apple.mail", name: "Mail"),
            ActionAppSuggestion(bundleID: "com.apple.Safari", name: "Safari"),
        ])
    }

    @Test("application names are taken as they are, not parsed out of rule descriptions")
    func applicationSuggestionNamesAreVerbatim() async throws {
        let source = RunningApplicationSource(probe: FakeWorkspaceProbe(running: [
            RunningApp(bundleID: "com.example.status", name: "Who is running"),
        ]))
        await source.refresh()
        let (_, model) = try makeModel(sources: [source])
        #expect(model.applicationSuggestions == [
            ActionAppSuggestion(bundleID: "com.example.status", name: "Who is running"),
        ])
    }

    @Test("no running application source means no suggestions")
    func noApplicationSuggestions() throws {
        let (_, model) = try makeModel()
        #expect(model.applicationSuggestions.isEmpty)
    }

    // MARK: Test action

    @Test("test action performs the draft through the performer and reports success")
    func testActionSuccess() async throws {
        let (harness, model) = try makeModel()
        let result = await model.test(draft(.openApplication, ["bundleID": " com.apple.Safari "]))
        #expect(harness.actuator.calls == [.openApplication("com.apple.Safari")])
        #expect(result.isSuccess)
        #expect(model.testResult == result)
        #expect(!model.isTesting)
    }

    @Test("test action uses a registered fake handler too")
    func testActionRecorder() async throws {
        let (harness, model) = try makeModel()
        let result = await model.test(draft(RecordingActionHandler.type, ["name": "ping"]))
        #expect(harness.recorder.performed == ["ping"])
        #expect(result.isSuccess)
    }

    @Test("test action reports the handler's failure")
    func testActionFailure() async throws {
        let (_, model) = try makeModel(runnerResults: ["false": .exited(1)])
        let result = await model.test(draft(.shellScript, ["command": "false"]))
        #expect(!result.isSuccess)
        #expect(result.message == "The script exited with status 1.")
        let (_, failing) = try makeModel(actuatorError: .failed("No such app"))
        let failed = await failing.test(draft(.openApplication, ["bundleID": "com.nope"]))
        #expect(failed.message == "Could not open Unknown application")
    }

    @Test("test action does not perform an invalid draft")
    func testActionInvalid() async throws {
        let (harness, model) = try makeModel()
        let result = await model.test(draft(.openURL, ["url": "nope"]))
        #expect(!result.isSuccess)
        #expect(harness.actuator.calls.isEmpty)
    }

    @Test("test action by ID performs a saved action, even when disabled")
    func testSavedAction() async throws {
        let action = ActionItem(type: .speak, objects: [["text": "Hi"]], contextID: home.id, enabled: false)
        let (harness, model) = try makeModel(actions: [action])
        let result = await model.test(actionID: action.id)
        #expect(result?.isSuccess == true)
        #expect(harness.systemActuator.calls == [.speak("Hi")])
        #expect(await model.test(actionID: UUID()) == nil)
    }

    // MARK: Application rows

    @Test("open/quit drafts hold one row per app; other types keep a single parameter set")
    func applicationRows() {
        var open = ActionDraft(type: .openApplication, contextID: nil)
        #expect(open.rows == [[:]])
        #expect(open.canAddRow)
        #expect(!open.canRemoveRow)
        open.addRow()
        #expect(open.rows == [[:], [:]])
        #expect(open.canRemoveRow)
        open.removeRow(at: 0)
        open.removeRow(at: 5)
        #expect(open.rows == [[:]])
        #expect(ActionDraft(type: .quitApplication, contextID: nil).canAddRow)
        #expect(ActionTypeInfo.info(for: .openApplication)?.isApplication == true)
        #expect(ActionTypeInfo.info(for: .quitApplication)?.isApplication == true)
        #expect(ActionTypeInfo.info(for: .openApplication)?.addRowTitle == "Add application")

        var speak = ActionDraft(type: .speak, contextID: nil)
        #expect(!speak.canAddRow)
        speak.addRow()
        #expect(speak.rows.count == 1)
        speak.parameter = ["text": "Hi"]
        #expect(speak.rows == [["text": "Hi"]])
        speak.changeType(to: .openApplication)
        #expect(speak.rows == [[:]])
    }

    @Test("editing an open action shows every app as a row")
    func draftRowsForExisting() throws {
        let action = ActionItem(type: .openApplication, objects: [zoom, slack], contextID: home.id)
        let (_, model) = try makeModel(actions: [action])
        let draft = try #require(model.draft(for: action.id))
        #expect(draft.rows == [zoom, slack])
        #expect(draft.parameter == zoom)
    }

    @Test("a picked application fills the focused blank row, else the first blank one, else is appended")
    func addApplicationFillsOrAppends() throws {
        let (_, model) = try makeModel()
        var open = draft(.openApplication, rows: [zoom, [:], [:]])
        model.addApplication(slack, to: &open, focusedRow: 2)
        #expect(open.rows == [zoom, [:], slack])
        let safari = ["bundleID": "com.apple.Safari", "name": "Safari"]
        model.addApplication(safari, to: &open, focusedRow: 0)
        #expect(open.rows == [zoom, safari, slack])
        model.addApplication(mail, to: &open, focusedRow: nil)
        #expect(open.rows == [zoom, safari, slack, mail])
    }

    @Test("a picked application already in the list (case-insensitive bundle ID) is not added again")
    func addApplicationSkipsDuplicates() throws {
        let (_, model) = try makeModel()
        var quit = draft(.quitApplication, rows: [zoom, [:]])
        model.addApplication(["bundleID": "US.ZOOM.XOS", "name": "Zoom"], to: &quit, focusedRow: 1)
        #expect(quit.rows == [zoom, [:]])
        #expect(model.contains(["bundleID": "us.ZOOM.xos"], in: quit))
        #expect(!model.contains(slack, in: quit))
    }

    @Test("open/quit need at least one application; blank rows next to apps are fine")
    func applicationValidation() throws {
        let (_, model) = try makeModel()
        #expect(issueFields(model, draft(.openApplication, rows: [[:]])) == [ActionValidationIssue.rowsField])
        #expect(issueFields(model, draft(.quitApplication, rows: [[:], ["bundleID": " "]]))
                == [ActionValidationIssue.rowsField])
        #expect(model.issue(for: ActionValidationIssue.rowsField, in: draft(.openApplication, rows: [[:]]))
                == "Choose at least one application.")
        #expect(model.isValid(draft(.openApplication, rows: [zoom, [:]])))
        #expect(model.isValid(draft(.quitApplication, rows: [zoom, slack])))
    }

    @Test("saving open/quit drops blank rows, trims, dedupes by bundle ID and keeps names in row order")
    func saveApplicationRows() throws {
        let (harness, model) = try makeModel()
        let rows: [[String: String]] = [[:], ["bundleID": " us.zoom.xos ", "name": " zoom.us "], slack,
                                        ["bundleID": "US.ZOOM.XOS", "name": "Zoom"], ["bundleID": ""]]
        #expect(model.save(draft(.openApplication, rows: rows, context: work.id)))
        let saved = try #require(harness.coordinator.actions.first)
        #expect(saved.objects == [zoom, slack])
        // The table generates the summary, so it follows later row changes.
        #expect(saved.description.isEmpty)
    }

    @Test("unknown types keep every row unchanged")
    func unknownTypeKeepsRows() throws {
        let (harness, model) = try makeModel()
        let rows = [["name": "a"], ["name": "b"]]
        #expect(model.save(draft(RecordingActionHandler.type, rows: rows)))
        #expect(harness.coordinator.actions.first?.objects == rows)
    }

    @Test("open/quit summaries name the apps: catalog, then stored name, then Unknown application")
    func applicationSummaries() async throws {
        let apps = await catalog([("us.zoom.xos", "Zoom")])
        let (_, model) = try makeModel(applications: apps)
        #expect(model.summary(type: .openApplication, objects: [zoom]) == "Open Zoom")
        #expect(model.summary(type: .openApplication, objects: [zoom, slack]) == "Open Zoom, Slack")
        #expect(model.summary(type: .openApplication, objects: [zoom, [:], slack, mail]) == "Open Zoom, Slack +1")
        #expect(model.summary(type: .quitApplication, objects: [["bundleID": "com.nope"], slack])
                == "Quit Unknown application, Slack")
        #expect(model.summary(type: .openApplication, objects: [[:]]) == "Open applications")
        #expect(model.displayName(of: slack) == "Slack")
        #expect(model.displayName(of: zoom) == "Zoom")
        #expect(model.applicationURL(of: zoom)?.lastPathComponent == "Zoom.app")
        #expect(model.applicationURL(of: [:]) == nil)
    }

    @Test("table rows summarise apps by name and replace 1.0.0 summaries that named bundle IDs")
    func applicationTableRows() throws {
        let actions = [
            ActionItem(type: .openApplication, objects: [zoom, slack, mail], contextID: work.id),
            ActionItem(type: .quitApplication, objects: [["bundleID": "com.apple.Safari", "name": "Safari"]],
                       contextID: home.id, description: "Quit com.apple.Safari"),
            ActionItem(type: .openApplication, objects: [slack], contextID: home.id, description: "Chat"),
        ]
        let (_, model) = try makeModel(actions: actions)
        #expect(model.rows.map(\.description) == ["Open zoom.us, Slack +1", "Quit Safari", "Chat"])
        // The 1.0.0 summary is not carried into the editor, so saving regenerates it.
        #expect(model.draft(for: actions[1].id)?.description == "")
        #expect(model.draft(for: actions[2].id)?.description == "Chat")
    }

    @Test("1.0.0 open/quit summaries that went stale (app or type changed later) are still treated as generated")
    func staleLegacyApplicationSummaries() throws {
        let actions = [
            // The app was changed after 1.0.0 generated the description.
            ActionItem(type: .openApplication, objects: [slack], contextID: home.id, description: "Open us.zoom.xos"),
            // The type was changed from open to quit.
            ActionItem(type: .quitApplication, objects: [mail], contextID: home.id, description: "Open com.apple.mail"),
            ActionItem(type: .openApplication, objects: [mail, slack], contextID: home.id,
                       description: "Quit com.apple.Safari"),
            // Descriptions of the user's own are kept, including "Open <host>" on an Open URL action.
            ActionItem(type: .openApplication, objects: [slack], contextID: home.id, description: "Open Slack"),
            ActionItem(type: .openURL, objects: [["url": "https://intranet.local"]], contextID: home.id,
                       description: "Open intranet.local"),
        ]
        let (_, model) = try makeModel(actions: actions)
        #expect(model.rows.map(\.description) == [
            "Open Slack", "Quit Mail", "Open Mail, Slack", "Open Slack", "Open intranet.local",
        ])
        for action in actions.prefix(3) {
            #expect(model.draft(for: action.id)?.description == "")
        }
        for action in actions.suffix(2) {
            #expect(model.draft(for: action.id)?.description == action.description)
        }
        BundleIDVisibility.assertNone(in: model.rows.map(\.description))
    }

    @Test("test action opens every app and reports results by name")
    func testApplicationRows() async throws {
        let apps = await catalog([("us.zoom.xos", "Zoom")])
        let (harness, model) = try makeModel(applications: apps)
        let result = await model.test(draft(.openApplication, rows: [zoom, [:], slack]))
        #expect(harness.actuator.calls == [.openApplication("us.zoom.xos"),
                                           .openApplication("com.tinyspeck.slackmacgap")])
        #expect(result == .success("“Open Zoom, Slack” ran successfully."))

        let (_, failing) = try makeModel(actuatorError: .failed("No app us.zoom.xos"), applications: apps)
        let failed = await failing.test(draft(.quitApplication, rows: [zoom, slack]))
        #expect(failed == .failure("Could not quit Zoom, Slack"))

        let invalid = await model.test(draft(.openApplication, rows: [[:]]))
        #expect(invalid == .failure("Choose at least one application."))
    }

    @Test("no action editor text shows a bundle ID")
    func noBundleIDsVisible() async throws {
        let apps = await catalog([("com.apple.Safari", "Safari")])
        let actions = [
            ActionItem(type: .openApplication, objects: [zoom, slack, ["bundleID": "com.apple.FaceTime"]],
                       contextID: work.id),
            ActionItem(type: .quitApplication, objects: [["bundleID": "com.apple.Safari"]], contextID: home.id),
            ActionItem(type: .quitApplication, objects: [["bundleID": "com.apple.mail"]], contextID: home.id),
            // 1.0.0 saved generated summaries that named bundle IDs.
            ActionItem(type: .openApplication, objects: [["bundleID": "com.apple.mail"]], contextID: home.id,
                       description: "Open com.apple.mail"),
            ActionItem(type: .quitApplication, objects: [["bundleID": "us.zoom.xos"]], contextID: home.id,
                       description: "Quit us.zoom.xos"),
        ]
        let probe = FakeWorkspaceProbe(running: [RunningApp(bundleID: "com.apple.Safari", name: "Safari")])
        let source = RunningApplicationSource(probe: probe)
        await source.refresh()
        let (_, model) = try makeModel(actions: actions, sources: [source],
                                       actuatorError: .failed("No application with bundle ID com.apple.mail"),
                                       applications: apps)
        var texts = model.rows.flatMap { [$0.description, $0.typeTitle] }
        for action in actions {
            let draft = try #require(model.draft(for: action.id))
            texts.append(draft.description)
            texts += draft.rows.map { model.displayName(of: $0) }
            texts.append(model.summary(type: draft.type, objects: draft.rows))
            texts.append(await model.test(draft).message)
            texts.append(try #require(await model.test(actionID: action.id)).message)
        }
        texts += model.applicationSuggestions.map(\.name)
        for type in [ActionType.openApplication, .quitApplication] {
            texts += model.validationIssues(for: draft(type, rows: [[:]])).map(\.message)
            texts += model.validationIssues(for: draft(type, rows: [])).map(\.message)
            texts.append(model.summary(type: type, objects: [[:]]))
        }
        for info in ActionTypeInfo.catalog {
            texts += [info.title, info.addRowTitle]
            for field in info.fields {
                texts += [field.label, field.invalidMessage]
                switch field.kind {
                case .text(let placeholder), .multiline(let placeholder): texts.append(placeholder)
                case .choice(let choices): texts += choices.map(\.title)
                case .application: break
                }
            }
        }
        #expect(texts.count > 40)
        BundleIDVisibility.assertNone(in: texts)
    }
}

@Suite("ActionEditorModel cards")
@MainActor
struct ActionCardTests {
    let home = ContextItem(name: "Home", iconColor: .blue)
    let work = ContextItem(name: "Work", iconColor: .purple)

    private func makeModel(_ actions: [ActionItem], applications: ApplicationCatalog = .empty()) throws -> ActionEditorModel {
        let harness = try ActionHarness(contexts: [home, work], actions: actions, applications: applications)
        return ActionEditorModel(coordinator: harness.coordinator)
    }

    private func row(_ action: ActionItem, applications: ApplicationCatalog = .empty()) throws -> ActionRow {
        try #require(makeModel([action], applications: applications).rows.first)
    }

    /// (type, objects, expected chips) for `chipsPerType`.
    nonisolated static let chipCases: [(ActionType, [[String: String]], [String])] = [
        (.openURL, [["url": "https://intranet.example.com/start?x=1"]], ["intranet.example.com"]),
        // No host: the raw text.
        (.openURL, [["url": "notes"]], ["notes"]),
        // Several objects of a non-app type: one chip each, in order.
        (.openURL, [["url": "https://a.example.com"], ["url": "https://b.example.com"]],
         ["a.example.com", "b.example.com"]),
        (.desktopBackground, [["path": "~/Pictures/Beach.heic"]], ["Beach.heic"]),
        (.speak, [["text": "Welcome home"]], ["“Welcome home”"]),
        // An empty text gives no empty quotes.
        (.speak, [["text": "", "voice": "Alex"]], []),
        (.notification, [["title": "Arrived"]], ["“Arrived”"]),
        (.mute, [["state": "on"]], ["Output muted"]),
        (.mute, [["state": "off"]], ["Output unmuted"]),
        (.mute, [["state": "toggle"]], ["Mute toggled"]),
        (.wifiPower, [["state": "off"]], ["Wi-Fi off"]),
        (.wifiPower, [["state": "on"]], ["Wi-Fi on"]),
        (.shellScript, [["command": "/usr/local/bin/backup.sh --full\nexit"]], ["/usr/local/bin/backup.sh --full"]),
        (.shellScript, [["command": String(repeating: "x", count: 45)]], [String(repeating: "x", count: 40) + "…"]),
        (.appleScript, [["script": "tell application \"Finder\" to activate\nend"]],
         ["tell application \"Finder\" to activate"]),
    ]

    @Test("chips name the objects of each action type and never show a bundle ID",
          arguments: ActionCardTests.chipCases)
    func chipsPerType(type: ActionType, objects: [[String: String]], expected: [String]) throws {
        let action = ActionItem(type: type, objects: objects, contextID: home.id)
        let chips = try row(action).chips
        #expect(chips == expected)
        BundleIDVisibility.assertNone(in: chips)
    }

    @Test("open and quit actions list one chip per app by display name")
    func applicationChips() throws {
        let action = ActionItem(
            type: .openApplication,
            objects: [["bundleID": "us.zoom.xos", "name": "zoom.us"], [:], ["bundleID": "com.apple.mail", "name": "Mail"]],
            contextID: work.id)
        let chips = try row(action).chips
        #expect(chips == ["zoom.us", "Mail"])
        BundleIDVisibility.assertNone(in: chips)
    }

    @Test("an action without parameters has no chips")
    func noChips() throws {
        #expect(try row(ActionItem(type: .pauseMusic, objects: [[:]], contextID: home.id)).chips.isEmpty)
    }

    @Test("the badge says when the action runs and Off when it is disabled")
    func badgeText() throws {
        func badge(_ when: ActionWhen, enabled: Bool = true) throws -> String {
            try row(ActionItem(type: .pauseMusic, objects: [[:]], contextID: home.id, when: when, enabled: enabled)).badgeText
        }
        #expect(try badge(.arrival) == "On arrival")
        #expect(try badge(.departure) == "On leaving")
        #expect(try badge(.both) == "Arrival and leaving")
        #expect(try badge(.arrival, enabled: false) == "Off")
    }

    @Test("the subtitle names the context and the delay",
          arguments: [(0.0, "Home"), (5.0, "Home · after 5 s"), (90.0, "Home · after 1 min 30 s"),
                      (-1.0, "Home · invalid delay")])
    func subtitle(delay: TimeInterval, expected: String) throws {
        let action = ActionItem(type: .pauseMusic, objects: [[:]], contextID: home.id, delay: delay)
        #expect(try row(action).subtitleText == expected)
    }

    @Test("the delay suffix follows the context name in the subtitle",
          arguments: [(0.0, ""), (5.0, " · after 5 s"), (-1.0, " · invalid delay")])
    func delaySuffix(delay: TimeInterval, expected: String) throws {
        let action = ActionItem(type: .pauseMusic, objects: [[:]], contextID: home.id, delay: delay)
        let row = try row(action)
        #expect(row.delaySuffixText == expected)
        #expect(row.subtitleText == row.contextName + expected)
    }

    @Test("the card title is the type title, or the description the user wrote")
    func titles() throws {
        let plain = ActionItem(type: .openURL, objects: [["url": "https://example.com"]], contextID: home.id)
        let named = ActionItem(type: .openURL, objects: [["url": "https://example.com"]], contextID: home.id,
                               description: "Start page")
        let summarised = ActionItem(type: .openURL, objects: [["url": "https://example.com"]], contextID: home.id,
                                    description: "Open https://example.com")
        #expect(try row(plain).title == "Open URL")
        #expect(try row(named).title == "Start page")
        #expect(try row(summarised).title == "Open URL")
    }

    @Test("the header counts actions and enabled actions")
    func headerText() throws {
        let on = ActionItem(type: .pauseMusic, objects: [[:]], contextID: home.id)
        let off = ActionItem(type: .pauseMusic, objects: [[:]], contextID: home.id, enabled: false)
        #expect(try makeModel([on, off, on]).headerText == "3 actions · 2 enabled")
        #expect(try makeModel([on]).headerText == "1 action · 1 enabled")
        #expect(try makeModel([]).headerText == "0 actions · 0 enabled")
    }

    @Test("VoiceOver gets one label with title, chips, context, trigger, delay and state")
    func accessibilityLabel() throws {
        let action = ActionItem(type: .speak, objects: [["text": "Hi"]], contextID: home.id, delay: 5)
        #expect(try row(action).accessibilityLabel == "Speak text, “Hi”, Home, after 5 s, On arrival, enabled")
        let off = ActionItem(type: .speak, objects: [["text": "Hi"]], contextID: home.id, enabled: false)
        #expect(try row(off).accessibilityLabel == "Speak text, “Hi”, Home, On arrival, off")
    }

    @Test("VoiceOver says 'On leaving' for departure actions and names an invalid delay")
    func accessibilityLabelDepartureAndInvalidDelay() throws {
        let leaving = ActionItem(type: .speak, objects: [["text": "Bye"]], contextID: home.id, when: .departure)
        #expect(try row(leaving).accessibilityLabel == "Speak text, “Bye”, Home, On leaving, enabled")
        let both = ActionItem(type: .speak, objects: [["text": "Hi"]], contextID: home.id, when: .both)
        #expect(try row(both).accessibilityLabel == "Speak text, “Hi”, Home, Arrival and leaving, enabled",
                "the same wording as the trigger badge")
        let invalid = ActionItem(type: .speak, objects: [["text": "Hi"]], contextID: home.id, delay: -1)
        #expect(try row(invalid).accessibilityLabel == "Speak text, “Hi”, Home, invalid delay, On arrival, enabled")
    }

    @Test("one trigger wording for badge, VoiceOver and filters; the editor picker keeps its short labels")
    func whenTitles() {
        #expect(ActionWhen.allCases.map(\.title) == ["On arrival", "On leaving", "Arrival and leaving"])
        #expect(ActionWhen.allCases.map(\.pickerTitle) == ["On arrival", "On departure", "Both"])
        #expect(ActionTriggerFilter.allCases.map(\.title) == ["Any time", "On arrival", "On leaving"])
    }

    @Test("the enable switch is labelled with the card title")
    func enabledSwitchLabel() throws {
        let action = ActionItem(type: .speak, objects: [["text": "Hi"]], contextID: home.id)
        #expect(try row(action).enabledSwitchLabel == "Speak text enabled")
    }

    @Test("an empty description field shows the generated summary as its placeholder")
    func descriptionPlaceholder() throws {
        let model = try makeModel([])
        #expect(model.descriptionPlaceholder(type: .speak, objects: [["text": "Hi"]]) == "Shown as “Say “Hi””")
    }

    @Test("unknown action types fall back to a symbol that exists")
    func fallbackSystemImage() {
        #expect(ActionTypeInfo.fallbackSystemImage == "bolt")
        #expect(NSImage(systemSymbolName: ActionTypeInfo.fallbackSystemImage, accessibilityDescription: nil) != nil)
    }

    // MARK: Application tiles

    @Test("open/quit tiles follow the draft rows by display name and icon location; blank rows are placeholders")
    func applicationTiles() async throws {
        let installed = [InstalledApplication(bundleID: "us.zoom.xos", name: "zoom.us",
                                              url: URL(fileURLWithPath: "/Applications/zoom.us.app"))]
        let apps = ApplicationCatalog(enumerator: FixedApplicationEnumerator(installed), lookup: FixedApplicationLookup())
        await apps.refresh()
        let model = try makeModel([], applications: apps)
        var draft = ActionDraft(type: .openApplication, contextID: home.id)
        draft.rows = [["bundleID": "us.zoom.xos", "name": "Zoom"], [:], ["bundleID": "com.example.gone"]]
        let tiles = model.applicationTiles(in: draft)
        #expect(tiles.map(\.id) == draft.rowIDs)
        #expect(tiles.map(\.title) == ["zoom.us", nil, ApplicationCatalog.unknownName])
        #expect(tiles.map(\.isPlaceholder) == [false, true, false])
        #expect(tiles.map { $0.url?.lastPathComponent } == ["zoom.us.app", nil, nil])
        BundleIDVisibility.assertNone(in: tiles.compactMap(\.title))
    }

    @Test("types that take no application have no tiles")
    func applicationTilesOtherTypes() throws {
        let model = try makeModel([])
        var draft = ActionDraft(type: .openURL, contextID: home.id)
        draft.parameter = ["url": "https://example.com"]
        #expect(model.applicationTiles(in: draft).isEmpty)
    }

    // MARK: Filters

    private func filterModel() throws -> (ActionEditorModel, [ActionItem]) {
        let actions = [
            ActionItem(type: .pauseMusic, objects: [[:]], contextID: home.id, when: .arrival),
            ActionItem(type: .speak, objects: [["text": "Bye"]], contextID: home.id, when: .departure),
            ActionItem(type: .openURL, objects: [["url": "https://café.example.com"]], contextID: work.id, when: .both),
            ActionItem(type: .mute, objects: [["state": "on"]], contextID: work.id, when: .arrival),
        ]
        return (try makeModel(actions), actions)
    }

    @Test("no filter keeps every action in order")
    func noFilter() throws {
        let (model, actions) = try filterModel()
        #expect(model.filteredRows().map(\.id) == actions.map(\.id))
    }

    @Test("the context filter keeps one context's actions")
    func contextFilter() throws {
        let (model, actions) = try filterModel()
        #expect(model.filteredRows(contextID: work.id).map(\.id) == [actions[2].id, actions[3].id])
    }

    @Test("the trigger filter includes actions that run on both",
          arguments: [(ActionTriggerFilter.arrival, [0, 2, 3]), (.leaving, [1, 2]), (.any, [0, 1, 2, 3])])
    func triggerFilter(filter: ActionTriggerFilter, expected: [Int]) throws {
        let (model, actions) = try filterModel()
        #expect(model.filteredRows(trigger: filter).map(\.id) == expected.map { actions[$0].id })
    }

    @Test("search ignores case and diacritics and looks at title, type, context and chips",
          arguments: [("CAFE", [2]), ("pause", [0]), ("work", [2, 3]), ("bye", [1]), ("  ", [0, 1, 2, 3]), ("zzz", [])])
    func search(query: String, expected: [Int]) throws {
        let (model, actions) = try filterModel()
        #expect(model.filteredRows(query: query).map(\.id) == expected.map { actions[$0].id })
    }

    @Test("filters combine")
    func combinedFilters() throws {
        let (model, actions) = try filterModel()
        #expect(model.filteredRows(contextID: work.id, trigger: .arrival, query: "mute").map(\.id) == [actions[3].id])
    }

    @Test("rows carry their context ID for filtering")
    func rowContextID() throws {
        let (model, _) = try filterModel()
        #expect(Set(model.rows.map(\.contextID)) == [home.id, work.id])
    }
}
