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
        actuatorError: ActionError? = nil, runnerResults: [String: CommandResult] = [:]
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
        var performer = ActionPerformer.standard(actuator: actuator, runner: runner, systemActuator: systemActuator)
        performer.register(recorder)
        coordinator = ControlAppCoordinator(
            store: store,
            registry: SourceRegistry(sources: sources),
            performer: performer,
            scheduler: ManualScheduler(),
            timer: FakeTimer(),
            triggers: FakeTriggers()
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
        actuatorError: ActionError? = nil, runnerResults: [String: CommandResult] = [:]
    ) throws -> (ActionHarness, ActionEditorModel) {
        let harness = try ActionHarness(contexts: [home, work], actions: actions, sources: sources,
                                        actuatorError: actuatorError, runnerResults: runnerResults)
        return (harness, ActionEditorModel(coordinator: harness.coordinator))
    }

    private func draft(_ type: ActionType, _ parameter: [String: String], context: UUID? = nil) -> ActionDraft {
        var draft = ActionDraft(type: type, contextID: context ?? home.id)
        draft.parameter = parameter
        return draft
    }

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
        #expect(issueFields(model, draft(.openApplication, ["bundleID": "  "])) == ["bundleID"])
        #expect(issueFields(model, draft(.quitApplication, [:])) == ["bundleID"])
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
        #expect(rows.map(\.whenText) == ["On arrival", "On departure", "Both"])
        #expect(rows.map(\.delayText) == ["None", "2.5 s", "1 min 30 s"])
        #expect(rows.map(\.enabled) == [true, true, false])
    }

    @Test("summaries describe each built-in type")
    func summaries() throws {
        let (_, model) = try makeModel()
        #expect(model.summary(type: .openApplication, parameter: ["bundleID": "com.apple.Safari"])
                == "Open com.apple.Safari")
        #expect(model.summary(type: .quitApplication, parameter: ["bundleID": "com.apple.Safari"])
                == "Quit com.apple.Safari")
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
}
