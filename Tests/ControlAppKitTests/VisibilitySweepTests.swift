import Foundation
import Testing
@testable import ControlAppKit

/// Bundle IDs of the sweep fixtures beyond `BundleIDVisibility.commonFixtures`.
private let unknownApp = "com.example.unknown-app"
private let music = "com.apple.Music"
private let spotify = "com.spotify.client"
private let sweepFixtures = BundleIDVisibility.commonFixtures + [unknownApp, music, spotify]

private let zoom = "us.zoom.xos", slack = "com.tinyspeck.slackmacgap", mail = "com.apple.mail"
private let safari = "com.apple.Safari"

/// A coordinator with the real app sources and action handlers (wired to fakes), an app catalog that knows Zoom,
/// Slack, Mail and Safari, and a configuration holding every rule and action type that can carry an app, in the
/// shapes 1.0.0 saved (generated descriptions naming bundle IDs, objects without `name`) and 1.1.0 saves.
@MainActor
private final class SweepHarness {
    let directory: URL
    let home = ContextItem(name: "Home", iconColor: .blue)
    let work = ContextItem(name: "Work", iconColor: .purple)
    let scheduler = ManualScheduler()
    let notifier = RecordingNotifier()
    let actuator: FakeSystemActuator
    let coordinator: ControlAppCoordinator

    init() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("VisibilitySweepTests-\(UUID().uuidString)", isDirectory: true)
        let installed = [(zoom, "Zoom"), (slack, "Slack"), (mail, "Mail"), (safari, "Safari")].map {
            InstalledApplication(bundleID: $0.0, name: $0.1, url: URL(fileURLWithPath: "/Applications/\($0.1).app"))
        }
        let catalog = ApplicationCatalog(enumerator: FixedApplicationEnumerator(installed),
                                         lookup: FixedApplicationLookup())
        await catalog.refresh()

        // Every failure text an underlying layer could produce names the bundle ID.
        actuator = FakeSystemActuator(
            runningBundleIDs: [music, spotify], failingScriptMarker: spotify,
            scriptError: .failed("Can’t get application id \"\(spotify)\""),
            appFailures: [slack: ActionError.failed("No application with bundle ID \(slack)"),
                          unknownApp: ActionError.failed("No application with bundle ID \(unknownApp)")])
        let running = [RunningApp(bundleID: safari, name: "Safari"), RunningApp(bundleID: zoom, name: "zoom.us")]
        let probe = FakeWorkspaceProbe(running: running, frontmost: running[0])
        let sources: [any EvidenceSource] = [
            RunningApplicationSource(probe: probe), ActiveApplicationSource(probe: probe),
            MicrophoneSource(probe: FakeMicrophoneProbe(capturing: [zoom]), workspaceProbe: probe),
        ]

        let rules = [
            // 1.0.0 generated descriptions name apps by bundle ID.
            Rule(type: .runningApplication, objects: [["bundleID": safari]], contextID: home.id,
                 description: "\(safari) is running"),
            Rule(type: .activeApplication, objects: [["bundleID": mail]], contextID: home.id,
                 description: "\(mail) is the active application"),
            Rule(type: .microphoneInUse, objects: [["bundleID": zoom], ["bundleID": slack]], contextID: home.id,
                 description: "Microphone in use by \(zoom), \(slack)"),
            // 1.0.0 kept a generated description when the app, the type or the app list changed later.
            Rule(type: .runningApplication, objects: [["bundleID": mail]], contextID: home.id,
                 description: "\(safari) is running"),
            Rule(type: .activeApplication, objects: [["bundleID": safari]], contextID: home.id,
                 description: "\(unknownApp) is running"),
            Rule(type: .microphoneInUse, objects: [["bundleID": zoom]], contextID: home.id,
                 description: "Microphone in use by \(slack), \(zoom)"),
            // 1.1.0 shapes without a description: names come from the catalog, the stored name or "Unknown".
            Rule(type: .runningApplication, objects: [["bundleID": unknownApp]], contextID: work.id),
            Rule(type: .activeApplication, objects: [["bundleID": zoom, "name": "zoom.us"], ["bundleID": unknownApp]],
                 contextID: work.id),
            Rule(type: .microphoneInUse, objects: [["bundleID": unknownApp, "name": "Recorder"]], contextID: work.id),
        ]
        let actions = [
            ActionItem(type: .openApplication, objects: [
                ["bundleID": zoom, "name": "zoom.us"], ["bundleID": slack, "name": "Slack"], ["bundleID": mail],
            ], contextID: home.id),
            ActionItem(type: .quitApplication, objects: [["bundleID": mail]], contextID: home.id,
                       description: "Quit \(mail)"),
            ActionItem(type: .openApplication, objects: [["bundleID": safari]], contextID: home.id,
                       description: "Open \(safari)"),
            ActionItem(type: .openApplication, objects: [["bundleID": unknownApp]], contextID: home.id),
            ActionItem(type: .quitApplication, objects: [["bundleID": unknownApp]], contextID: home.id,
                       description: "Quit \(unknownApp)"),
            // Stale 1.0.0 summaries: the app (then the type) changed after the description was generated.
            ActionItem(type: .openApplication, objects: [["bundleID": safari]], contextID: home.id,
                       description: "Open \(mail)"),
            ActionItem(type: .quitApplication, objects: [["bundleID": mail]], contextID: home.id,
                       description: "Open \(spotify)"),
            ActionItem(type: .pauseMusic, contextID: home.id),
            // A type this version does not know (e.g. from a newer config): its values are never shown.
            ActionItem(type: "thirdParty", objects: [["bundleID": unknownApp]], contextID: home.id),
            // Logged at load: its delay is invalid.
            ActionItem(type: .openApplication, objects: [["bundleID": zoom]], contextID: work.id, delay: -1,
                       description: "Open \(zoom)"),
        ]
        var settings = Settings()
        settings.switchSmoothing = false
        settings.notificationsEnabled = true
        settings.enabledSources = Set(sources.map(\.id))
        let store = ConfigStore(directory: directory)
        try store.save(Configuration(contexts: [home, work], rules: rules, actions: actions, settings: settings))
        coordinator = ControlAppCoordinator(
            store: store,
            registry: SourceRegistry(sources: sources),
            performer: .standard(actuator: actuator, runner: FakeCommandRunner(),
                                 systemActuator: FakeSystemControlActuator(),
                                 applicationName: catalog.nameResolver),
            scheduler: scheduler,
            timer: FakeTimer(),
            triggers: FakeTriggers(),
            notifier: notifier,
            applications: catalog
        )
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    /// Evaluates the rules, forces Home and runs every planned action and notification.
    func run() async {
        await coordinator.tick()
        coordinator.forceContext(home.id)
        await scheduler.runAll()
        await coordinator.tick()
    }
}

@Suite("Visibility sweep: no bundle IDs on any surface")
@MainActor
struct VisibilitySweepTests {
    @Test("event log lines name actions by their display summary, never by bundle ID or raw type")
    func eventLog() async throws {
        let harness = try await SweepHarness()
        await harness.run()
        let messages = harness.coordinator.eventLog.entries.map(\.message)

        BundleIDVisibility.assertNone(in: messages, fixtures: sweepFixtures)
        #expect(!messages.contains { $0.contains("openApplication") || $0.contains("quitApplication") },
                "raw action types in the log: \(messages)")
        #expect(messages.contains("Arrival action \"Open Zoom, Slack +1\" failed: Could not open Slack"))
        #expect(messages.contains("Arrival action \"Quit Mail\" performed"))
        #expect(messages.contains("Arrival action \"Open Safari\" performed"))
        #expect(messages.contains { $0.contains("action \"Open Unknown application\" failed") })
        #expect(messages.contains(
            "Arrival action \"Quit Unknown application\" failed: Could not quit Unknown application"))
        #expect(messages.contains { $0.contains("action \"Pause music\" failed") && $0.contains("Spotify") })
        #expect(messages.contains { $0.contains("Action \"Open Zoom\" has an invalid delay") })
        #expect(messages.contains(
            "Arrival action \"thirdParty\" failed: No handler for the action type “thirdParty”."))
        // Normal lines name contexts only; detailed rule lines name rules by their display text.
        #expect(messages.contains("Switched to Home"))
        // The Advanced pane shows the same lines, the detailed ones included when the detailed log is on.
        let model = AdvancedSettingsModel(coordinator: harness.coordinator)
        BundleIDVisibility.assertNone(in: model.logRows.map(\.message), fixtures: sweepFixtures)
        model.showsDetailedLog = true
        let rows = model.logRows.map(\.message)
        #expect(rows.contains { $0.hasPrefix("Rule \"Safari is running\" (Running application, Home, ") })
        #expect(rows.contains { $0.hasPrefix("Rule \"Mail is the active application\" (Active application, Home, ") })
        #expect(rows.contains { $0.hasPrefix("Rule \"Zoom, Slack\" (Microphone in use, Home, ") })
        #expect(rows.contains { $0.hasPrefix("Rule \"Unknown application is running\" (Running application, Work, ") })
        #expect(rows.contains { $0.hasPrefix("Switching decision: ") })
        // Pause Music reports its players by name, the failing script's bundle ID replaced by the player name.
        #expect(rows.contains("Arrival action \"Pause music\" (Home): Apple Music is running, pause script sent"))
        #expect(rows.contains {
            $0.hasPrefix("Arrival action \"Pause music\" (Home): Spotify is running, pause script failed: ")
        })
        BundleIDVisibility.assertNone(in: rows, fixtures: sweepFixtures)
    }

    @Test("notifications, the menu, evidence sources, rules and actions tables, suggestions and test results")
    func surfaces() async throws {
        let harness = try await SweepHarness()
        await harness.run()
        let coordinator = harness.coordinator
        var strings: [String] = harness.notifier.posted.flatMap { [$0.title, $0.body] }
        #expect(strings.contains("Switched to Home"))

        let menu = MenuBarModel(coordinator: coordinator)
        strings += [menu.title ?? "", menu.stickyCaption ?? "", menu.switchingToggleTitle, menu.checkForUpdatesTitle]
        strings += menu.headerLines
        strings += [menu.autoTitle, menu.contextsHeaderTitle, menu.moreContextsTitle, menu.hintText,
                    menu.evaluateTitle, menu.openWindowTitle, menu.quitTitle, menu.noContextsText,
                    menu.ringAccessibilityHint, menu.autoAccessibilityValue]
        let rings = menu.rings
        strings += (rings.visible + rings.overflow).flatMap {
            [$0.title, $0.indentedName, $0.statusText, $0.accessibilityLabel, $0.helpText]
        }
        strings.append(rings.overflowButtonTitle)

        let outline = ContextOutlineModel(coordinator: coordinator)
        strings += [outline.activeSummary, outline.activeChipAccessibilityLabel, outline.thresholdFooterText]

        let sources = EvidenceSourcesModel(coordinator: coordinator)
        strings += [sources.summaryText]
        strings += sources.rows.flatMap { [$0.name, $0.ruleTypesText, $0.ruleCountText, $0.statusText,
                                           $0.statusDetail ?? "", $0.bannerTitle] }

        let rules = RuleEditorModel(coordinator: coordinator)
        strings += rules.rows.flatMap { [$0.typeTitle, $0.description, $0.contextName, $0.title, $0.enabledSwitchLabel] }
        strings += coordinator.rules.map { rules.descriptionPlaceholder(type: $0.type, objects: $0.objects) }
        for type in [RuleType.runningApplication, .activeApplication, .microphoneInUse] {
            let draft = RuleDraft(type: type, rows: coordinator.rules.filter { $0.type == type }.flatMap(\.objects),
                                  contextID: nil)
            strings += rules.applicationTiles(in: draft).compactMap(\.removeLabel)
        }
        strings += rules.alerts.flatMap { [$0.title, $0.message] }
        for type in [RuleType.runningApplication, .activeApplication, .microphoneInUse] {
            strings += rules.suggestions(for: type).map(\.description)
        }

        let actions = ActionEditorModel(coordinator: coordinator)
        strings += actions.rows.flatMap {
            [$0.typeTitle, $0.description, $0.contextName, $0.title, $0.badgeText, $0.accessibilityLabel,
             $0.enabledSwitchLabel]
        }
        strings += coordinator.actions.map { actions.descriptionPlaceholder(type: $0.type, objects: $0.objects) }
        for action in coordinator.actions {
            if let result = await actions.test(actionID: action.id) { strings.append(result.message) }
        }
        strings += actions.applicationSuggestions.map(\.name)

        #expect(rules.rows.map(\.description).contains("Safari is running"))
        #expect(actions.rows.map(\.description).contains("Quit Mail"))
        #expect(actions.rows.map(\.description).contains("thirdParty"))
        BundleIDVisibility.assertNone(in: strings, fixtures: sweepFixtures)
    }

    @Test("Pause Music failures name the player, even when the script error names its bundle ID")
    func pauseMusicMessage() async throws {
        let actuator = FakeSystemActuator(
            runningBundleIDs: [music, spotify], failingScriptMarker: "com.",
            scriptError: .failed("Can’t get application id \"\(spotify)\" or \"\(music.uppercased())\""))
        let error = await #expect(throws: ActionError.self) {
            try await PauseMusicAction(actuator: actuator).perform([[:]])
        }
        let message = error.map { ActionEditorModel.message(for: $0) } ?? ""
        #expect(message.hasPrefix("Could not pause Apple Music: "))
        #expect(message.contains("; Spotify: "))
        BundleIDVisibility.assertNone(in: [message], fixtures: [music, spotify])
    }

    @Test("a running app without a localized name is named after its bundle file, never by bundle ID")
    func runningAppNameFallback() {
        let url = URL(fileURLWithPath: "/Applications/Recorder Pro.app")
        #expect(NSWorkspaceProbe.displayName(localizedName: "Recorder", bundleURL: url) == "Recorder")
        #expect(NSWorkspaceProbe.displayName(localizedName: "  ", bundleURL: url) == "Recorder Pro")
        #expect(NSWorkspaceProbe.displayName(localizedName: nil, bundleURL: url) == "Recorder Pro")
        #expect(NSWorkspaceProbe.displayName(localizedName: nil, bundleURL: nil) == ApplicationCatalog.unknownName)
    }

    @Test("the workspace actuator's missing-app error names no bundle ID")
    func actuatorMissingApplication() async {
        let missing = "com.example.missing-\(UUID().uuidString.lowercased())"
        let error = await #expect(throws: ActionError.self) {
            try await WorkspaceSystemActuator().openApplication(bundleID: missing)
        }
        let message = error.map { ActionEditorModel.message(for: $0) } ?? ""
        #expect(message == "Could not find the application")
        BundleIDVisibility.assertNone(in: [message], fixtures: [missing])
    }

    @Test("action type labels and editor field texts carry no bundle IDs")
    func actionCatalogTexts() {
        let strings = ActionTypeInfo.catalog.flatMap { info in
            [info.title, info.addRowTitle] + info.fields.flatMap { [$0.label, $0.invalidMessage] }
        }
        BundleIDVisibility.assertNone(in: strings, fixtures: sweepFixtures)
        #expect(!strings.contains { $0.localizedCaseInsensitiveContains("bundle") })
    }
}
