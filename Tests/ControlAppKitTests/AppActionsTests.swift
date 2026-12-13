import Foundation
import Testing
@testable import ControlAppKit

// MARK: - Fakes

/// Records every actuator call; optionally fails all calls with `error`. `runningBundleIDs` answers
/// `isApplicationRunning` (not recorded); AppleScript calls whose source contains `failingScriptMarker` throw
/// `scriptError` after being recorded (`otherScriptError`, when set, instead: an error that is no `ActionError`).
/// Open/quit calls for a bundle ID in `appFailures` throw its error after being recorded; for one in `hangingBundleIDs`
/// they are recorded and do not return (ignoring cancellation) until `releaseHung()`.
final class FakeSystemActuator: SystemActuator, @unchecked Sendable {
    enum Call: Hashable {
        case openApplication(String)
        case openURL(URL)
        case quitApplication(String)
        case runAppleScript(String, timeout: TimeInterval)
    }

    private let lock = NSLock()
    private var _calls: [Call] = []
    private let error: ActionError?
    private let runningBundleIDs: Set<String>
    private let failingScriptMarker: String?
    private let scriptError: any Error
    private let appFailures: [String: any Error]
    private let hangingBundleIDs: Set<String>
    private var _released = false

    init(failingWith error: ActionError? = nil, runningBundleIDs: Set<String> = [],
         failingScriptMarker: String? = nil, scriptError: ActionError = .failed("script failed"),
         otherScriptError: (any Error)? = nil, appFailures: [String: any Error] = [:],
         hangingBundleIDs: Set<String> = []) {
        self.error = error
        self.runningBundleIDs = runningBundleIDs
        self.failingScriptMarker = failingScriptMarker
        self.scriptError = otherScriptError ?? scriptError
        self.appFailures = appFailures
        self.hangingBundleIDs = hangingBundleIDs
    }

    /// Lets every hung open/quit call return.
    func releaseHung() { lock.withLock { _released = true } }

    /// Records an open/quit call, then hangs or fails as configured for `bundleID`.
    private func recordApp(_ call: Call, bundleID: String) async throws {
        try record(call)
        if hangingBundleIDs.contains(bundleID) {
            // Deliberately ignores cancellation, like an app that never answers.
            while !lock.withLock({ _released }) {
                try? await Task.sleep(for: .milliseconds(5))
                await Task.yield()
            }
            return
        }
        if let failure = appFailures[bundleID] { throw failure }
    }

    var calls: [Call] {
        lock.withLock { _calls }
    }

    private func record(_ call: Call) throws {
        try lock.withLock {
            _calls.append(call)
            if let error { throw error }
        }
    }

    func openApplication(bundleID: String) async throws {
        try await recordApp(.openApplication(bundleID), bundleID: bundleID)
    }
    func openURL(_ url: URL) async throws { try record(.openURL(url)) }
    func quitApplication(bundleID: String) async throws {
        try await recordApp(.quitApplication(bundleID), bundleID: bundleID)
    }
    func runAppleScript(_ source: String, timeout: TimeInterval) async throws {
        try record(.runAppleScript(source, timeout: timeout))
        if let failingScriptMarker, source.contains(failingScriptMarker) { throw scriptError }
    }
    func isApplicationRunning(bundleID: String) async -> Bool { runningBundleIDs.contains(bundleID) }
}

private func item(_ type: ActionType, _ parameter: [String: String] = [:]) -> ActionItem {
    ActionItem(type: type, objects: [parameter], contextID: UUID())
}

private func performer(
    actuator: FakeSystemActuator = FakeSystemActuator(),
    runner: FakeCommandRunner = FakeCommandRunner()
) -> ActionPerformer {
    ActionPerformer(handlers: ActionPerformer.appActions(actuator: actuator, runner: runner))
}

/// Collects the lines an action reports through `ActionReport`.
@MainActor
final class ReportedLines {
    private(set) var all: [String] = []
    func append(_ line: String) { all.append(line) }
}

// MARK: - Registry

@Suite("Action performer registry")
struct ActionPerformerRegistryTests {
    @Test("app actions register all six types, pause music right after AppleScript")
    func registeredTypes() {
        let types = performer().registeredTypes
        #expect(types == [.openApplication, .quitApplication, .openURL, .shellScript, .appleScript, .pauseMusic])
    }

    @Test("unknown action type throws unknownType")
    func unknownType() async {
        await #expect(throws: ActionError.unknownType("nope")) {
            try await performer().perform(item("nope"))
        }
    }

    @Test("register replaces handler with same type")
    func registerReplaces() async throws {
        let first = FakeSystemActuator()
        let second = FakeSystemActuator()
        var performer = ActionPerformer(handlers: [OpenURLAction(actuator: first)])
        performer.register(OpenURLAction(actuator: second))

        try await performer.perform(item(.openURL, ["url": "https://example.com"]))

        #expect(first.calls.isEmpty)
        #expect(second.calls == [.openURL(URL(string: "https://example.com")!)])
        #expect(performer.registeredTypes == [.openURL])
    }

    @Test("perform with a report performs a handler without diagnostics and reports nothing")
    @MainActor
    func reportWithoutDiagnostics() async throws {
        let actuator = FakeSystemActuator()
        let lines = ReportedLines()
        try await performer(actuator: actuator).perform(item(.openURL, ["url": "https://example.com"]),
                                                        report: { lines.append($0) })
        #expect(actuator.calls == [.openURL(URL(string: "https://example.com")!)])
        #expect(lines.all.isEmpty)
        await #expect(throws: ActionError.unknownType("nope")) {
            try await performer().perform(item("nope"), report: { lines.append($0) })
        }
    }

    @Test("handler lookup by type exposes display name")
    func handlerLookup() {
        #expect(performer().handler(for: .openURL)?.name == "Open URL")
        #expect(performer().handler(for: "missing") == nil)
    }

    @Test("validate reports invalid parameters without performing")
    func validateOnly() throws {
        let actuator = FakeSystemActuator()
        let performer = performer(actuator: actuator)
        #expect(throws: ActionError.invalidParameter("url")) {
            try performer.validate(item(.openURL, ["url": ""]))
        }
        try performer.validate(item(.openURL, ["url": "https://example.com"]))
        #expect(actuator.calls.isEmpty)
    }
}

// MARK: - Actuator-backed actions

@Suite("App actions")
struct AppActionsTests {
    @Test("open application calls actuator with bundle ID")
    func openApplication() async throws {
        let actuator = FakeSystemActuator()
        try await performer(actuator: actuator).perform(item(.openApplication, ["bundleID": "com.apple.Safari"]))
        #expect(actuator.calls == [.openApplication("com.apple.Safari")])
    }

    @Test("quit application calls actuator with bundle ID")
    func quitApplication() async throws {
        let actuator = FakeSystemActuator()
        try await performer(actuator: actuator).perform(item(.quitApplication, ["bundleID": "com.apple.mail"]))
        #expect(actuator.calls == [.quitApplication("com.apple.mail")])
    }

    @Test("open URL calls actuator with parsed URL")
    func openURL() async throws {
        let actuator = FakeSystemActuator()
        try await performer(actuator: actuator).perform(item(.openURL, ["url": " https://example.com/a?b=1 "]))
        #expect(actuator.calls == [.openURL(URL(string: "https://example.com/a?b=1")!)])
    }

    @Test("AppleScript calls actuator with script source and the default timeout")
    func appleScript() async throws {
        let actuator = FakeSystemActuator()
        let script = "tell application \"Finder\" to activate"
        try await performer(actuator: actuator).perform(item(.appleScript, ["script": script]))
        #expect(actuator.calls == [.runAppleScript(script, timeout: AppleScriptAction.defaultTimeout)])
        #expect(AppleScriptAction.defaultTimeout == 5)
    }

    @Test("AppleScript timeout parameter overrides the default")
    func appleScriptTimeout() async throws {
        let actuator = FakeSystemActuator()
        try await performer(actuator: actuator).perform(item(.appleScript, ["script": "delay 20", "timeout": "30"]))
        #expect(actuator.calls == [.runAppleScript("delay 20", timeout: 30)])
    }

    @Test("missing or blank parameters throw invalidParameter and do not touch the actuator",
          arguments: [
              (ActionType.openApplication, [String: String](), "bundleID"),
              (.openApplication, ["bundleID": "  "], "bundleID"),
              (.quitApplication, [:], "bundleID"),
              (.openURL, [:], "url"),
              (.openURL, ["url": "not a url"], "url"),
              (.openURL, ["url": "example.com"], "url"),
              (.appleScript, ["script": "\n "], "script"),
              (.appleScript, ["script": "beep", "timeout": "abc"], "timeout"),
              (.appleScript, ["script": "beep", "timeout": "-1"], "timeout"),
              (.appleScript, ["script": "beep", "timeout": "3601"], "timeout"),
              (.shellScript, [:], "command"),
              (.shellScript, ["command": "true", "timeout": "abc"], "timeout"),
              (.shellScript, ["command": "true", "timeout": "0"], "timeout"),
              (.shellScript, ["command": "true", "timeout": "3600.5"], "timeout"),
              (.shellScript, ["command": "true", "timeout": "1e19"], "timeout"),
          ])
    func invalidParameter(type: ActionType, parameter: [String: String], key: String) async {
        let actuator = FakeSystemActuator()
        let runner = FakeCommandRunner()
        await #expect(throws: ActionError.invalidParameter(key)) {
            try await performer(actuator: actuator, runner: runner).perform(item(type, parameter))
        }
        #expect(actuator.calls.isEmpty)
        #expect(runner.calls.isEmpty)
    }

    @Test("an app the actuator cannot open is reported by name, not by the actuator's message")
    func actuatorFailure() async {
        let actuator = FakeSystemActuator(failingWith: .failed("no such app"))
        await #expect(throws: ActionError.failed("Could not open Unknown application")) {
            try await performer(actuator: actuator).perform(item(.openApplication, ["bundleID": "com.example.none"]))
        }
    }
}

// MARK: - Multi-app actions

private let zoom = "us.zoom.xos"
private let slack = "com.tinyspeck.slackmacgap"
private let mail = "com.apple.mail"
private let safari = "com.apple.Safari"

private func app(_ bundleID: String, _ name: String? = nil) -> [String: String] {
    var object = ["bundleID": bundleID]
    if let name { object["name"] = name }
    return object
}

/// The message of the `ActionError.failed` thrown by `operation`, nil when it throws nothing or something else.
private func failureMessage(
    isolation: isolated (any Actor)? = #isolation, _ operation: () async throws -> Void
) async -> String? {
    do {
        try await operation()
        return nil
    } catch ActionError.failed(let message) {
        return message
    } catch {
        return nil
    }
}

@Suite("Multi-app actions")
struct MultiAppActionsTests {
    @Test("open application opens every app in row order")
    func opensInOrder() async throws {
        let actuator = FakeSystemActuator()
        try await OpenApplicationAction(actuator: actuator).perform([app(safari), app(mail), app(zoom)])
        #expect(actuator.calls == [.openApplication(safari), .openApplication(mail), .openApplication(zoom)])
    }

    @Test("quit application quits every app in row order")
    func quitsInOrder() async throws {
        let actuator = FakeSystemActuator()
        try await QuitApplicationAction(actuator: actuator).perform([app(mail), app(safari)])
        #expect(actuator.calls == [.quitApplication(mail), .quitApplication(safari)])
    }

    @Test("a failing app does not stop the others; one error names every failure by display name")
    func continuesAfterFailure() async {
        let actuator = FakeSystemActuator(appFailures: [
            zoom: ActionError.failed("No application with bundle ID \(zoom)"),
            slack: CancellationError(),
        ])
        let handler = OpenApplicationAction(actuator: actuator)
        let message = await failureMessage {
            try await handler.perform([app(zoom, "Zoom"), app(mail, "Mail"), app(slack, "Slack")])
        }
        #expect(actuator.calls == [.openApplication(zoom), .openApplication(mail), .openApplication(slack)])
        #expect(message == "Could not open Zoom, Slack")
        BundleIDVisibility.assertNone(in: [message ?? ""])
    }

    @Test("quit failures are aggregated the same way")
    func quitFailure() async {
        let actuator = FakeSystemActuator(appFailures: [mail: ActionError.failed("Mail (\(mail)) refused")])
        let message = await failureMessage {
            try await QuitApplicationAction(actuator: actuator).perform([app(mail, "Mail"), app(safari, "Safari")])
        }
        #expect(actuator.calls == [.quitApplication(mail), .quitApplication(safari)])
        #expect(message == "Could not quit Mail")
        BundleIDVisibility.assertNone(in: [message ?? ""])
    }

    @Test("failed apps are named by the catalog, then the stored name, then \"Unknown application\"")
    @MainActor
    func displayNameOrder() async {
        let catalog = ApplicationCatalog(
            enumerator: FixedApplicationEnumerator(), lookup: FixedApplicationLookup(),
            index: ApplicationIndex(apps: [InstalledApplication(
                bundleID: zoom, name: "zoom.us", url: URL(fileURLWithPath: "/Applications/zoom.us.app"))]))
        let failure = ActionError.failed("nope")
        let actuator = FakeSystemActuator(appFailures: [zoom: failure, slack: failure, mail: failure])
        let handler = OpenApplicationAction(actuator: actuator, applicationName: catalog.nameResolver)
        let message = await failureMessage {
            try await handler.perform([app(zoom, "Zoom"), app(slack, "Slack"), app(mail)])
        }
        #expect(message == "Could not open zoom.us, Slack, Unknown application")
        BundleIDVisibility.assertNone(in: [message ?? ""])
    }

    @Test("without a catalog the stored name is used, else \"Unknown application\"")
    func defaultNames() async {
        let actuator = FakeSystemActuator(failingWith: .failed("nope"))
        let message = await failureMessage {
            try await performer(actuator: actuator).perform(ActionItem(
                type: .quitApplication, objects: [app(slack, " Slack "), app(zoom, "  ")], contextID: UUID()))
        }
        #expect(message == "Could not quit Slack, Unknown application")
    }

    @Test("an app that never answers is given up on after the per-app timeout and the rest still run")
    func perAppTimeout() async {
        let actuator = FakeSystemActuator(hangingBundleIDs: [zoom])
        let handler = OpenApplicationAction(actuator: actuator, perAppTimeout: 0.05)
        let start = Date()
        let message = await failureMessage {
            try await handler.perform([app(zoom, "Zoom"), app(slack, "Slack")])
        }
        #expect(Date().timeIntervalSince(start) < 2)
        #expect(actuator.calls == [.openApplication(zoom), .openApplication(slack)])
        #expect(message == "Could not open Zoom")
        actuator.releaseHung()
    }

    @Test("once cancelled (e.g. by the coordinator's watchdog) no further app is opened or quit")
    func cancellationStopsTheList() async {
        let apps = ["com.example.a", "com.example.b", "com.example.c", "com.example.d"]
        let actuator = FakeSystemActuator(hangingBundleIDs: Set(apps))
        defer { actuator.releaseHung() }
        for handler: any ActionHandler in [OpenApplicationAction(actuator: actuator, perAppTimeout: 0.1),
                                           QuitApplicationAction(actuator: actuator, perAppTimeout: 0.1)] {
            let before = actuator.calls.count
            let task = Task { try await handler.perform(apps.map { app($0, "App") }) }
            try? await Task.sleep(for: .milliseconds(30))
            task.cancel()
            let result = await task.result
            try? await Task.sleep(for: .milliseconds(600))
            #expect(actuator.calls.count - before == 1)
            #expect(throws: CancellationError.self) { try result.get() }
        }
    }

    @Test("the per-app timeout defaults to 10 s")
    func defaultPerAppTimeout() {
        #expect(ApplicationActions.defaultPerAppTimeout == 10)
    }

    @Test("time limit is the app count times the per-app timeout plus a margin", arguments: [1, 3, 12])
    func timeLimit(count: Int) {
        let objects = Array(repeating: app(safari), count: count)
        let margin = ApplicationActions.timeLimitMargin
        #expect(margin > 0)
        let apps = performer()
        let open = ActionItem(type: .openApplication, objects: objects, contextID: UUID())
        let quit = ActionItem(type: .quitApplication, objects: objects, contextID: UUID())
        #expect(apps.timeLimit(for: open) == Double(count) * 10 + margin)
        #expect(apps.timeLimit(for: quit) == Double(count) * 10 + margin)
        let quick = OpenApplicationAction(actuator: FakeSystemActuator(), perAppTimeout: 0.5)
        #expect(quick.timeLimit(objects) == Double(count) * 0.5 + margin)
    }

    @Test("every row needs a bundle ID; nothing is performed otherwise", arguments: [
        [[String: String]](),
        [["bundleID": "com.apple.Safari"], ["bundleID": "  ", "name": "Mail"]],
        [["name": "Zoom"], ["bundleID": "com.apple.Safari"]],
    ])
    func validation(objects: [[String: String]]) async {
        let actuator = FakeSystemActuator()
        for handler in [OpenApplicationAction(actuator: actuator), QuitApplicationAction(actuator: actuator)]
            as [any ActionHandler] {
            #expect(throws: ActionError.invalidParameter("bundleID")) { try handler.validate(objects) }
            await #expect(throws: ActionError.invalidParameter("bundleID")) { try await handler.perform(objects) }
        }
        #expect(actuator.calls.isEmpty)
    }
}

// MARK: - Pause music

@Suite("Pause music action")
struct PauseMusicActionTests {
    private static let musicScript =
        "if application id \"com.apple.Music\" is running then tell application id \"com.apple.Music\" to pause"
    private static let spotifyScript =
        "if application id \"com.spotify.client\" is running then tell application id \"com.spotify.client\" to pause"

    @Test("Music running: guarded pause script for com.apple.Music with a 10 s timeout")
    func musicRunning() async throws {
        let actuator = FakeSystemActuator(runningBundleIDs: ["com.apple.Music"])
        try await performer(actuator: actuator).perform(item(.pauseMusic))
        #expect(actuator.calls == [.runAppleScript(Self.musicScript, timeout: 10)])
    }

    @Test("Spotify running: guarded pause script for com.spotify.client")
    func spotifyRunning() async throws {
        let actuator = FakeSystemActuator(runningBundleIDs: ["com.spotify.client"])
        try await performer(actuator: actuator).perform(item(.pauseMusic))
        #expect(actuator.calls == [.runAppleScript(Self.spotifyScript, timeout: 10)])
    }

    @Test("both running: Music first, then Spotify")
    func bothRunning() async throws {
        let actuator = FakeSystemActuator(runningBundleIDs: ["com.apple.Music", "com.spotify.client"])
        try await performer(actuator: actuator).perform(item(.pauseMusic))
        #expect(actuator.calls == [.runAppleScript(Self.musicScript, timeout: 10),
                                   .runAppleScript(Self.spotifyScript, timeout: 10)])
    }

    @Test("neither running: no script, no launch")
    func neitherRunning() async throws {
        let actuator = FakeSystemActuator()
        try await performer(actuator: actuator).perform(item(.pauseMusic))
        #expect(actuator.calls.isEmpty)
    }

    @Test("Music script failure still pauses Spotify and throws a combined error naming Music")
    func musicFailure() async {
        let actuator = FakeSystemActuator(runningBundleIDs: ["com.apple.Music", "com.spotify.client"],
                                          failingScriptMarker: "com.apple.Music",
                                          scriptError: .failed("Not authorized"))
        await #expect(throws: ActionError.failed("Could not pause Apple Music: Not authorized")) {
            try await performer(actuator: actuator).perform(item(.pauseMusic))
        }
        #expect(actuator.calls == [.runAppleScript(Self.musicScript, timeout: 10),
                                   .runAppleScript(Self.spotifyScript, timeout: 10)])
    }

    @Test("failures of both players are listed together")
    func bothFail() async {
        let actuator = FakeSystemActuator(runningBundleIDs: ["com.apple.Music", "com.spotify.client"],
                                          failingScriptMarker: "to pause", scriptError: .timedOut)
        await #expect(throws: ActionError.failed(
            "Could not pause Apple Music: timed out; Spotify: timed out")) {
            try await performer(actuator: actuator).perform(item(.pauseMusic))
        }
    }

    @Test("a nonzero exit without a message is reported as the exit status")
    func exitStatusFailure() async {
        let actuator = FakeSystemActuator(runningBundleIDs: ["com.apple.Music"],
                                          failingScriptMarker: "to pause", scriptError: .exitStatus(1))
        await #expect(throws: ActionError.failed("Could not pause Apple Music: exit status 1")) {
            try await performer(actuator: actuator).perform(item(.pauseMusic))
        }
    }

    @Test("an error that is no ActionError is reported with its description")
    func foreignErrorFailure() async {
        struct Unreachable: LocalizedError {
            var errorDescription: String? { "player unreachable" }
        }
        let actuator = FakeSystemActuator(runningBundleIDs: ["com.spotify.client"],
                                          failingScriptMarker: "to pause", otherScriptError: Unreachable())
        await #expect(throws: ActionError.failed("Could not pause Spotify: player unreachable")) {
            try await performer(actuator: actuator).perform(item(.pauseMusic))
        }
    }

    @Test("reports each player by name: running and scripted, or not running")
    @MainActor
    func reportsPlayers() async throws {
        let actuator = FakeSystemActuator(runningBundleIDs: ["com.spotify.client"])
        let lines = ReportedLines()
        try await performer(actuator: actuator).perform(item(.pauseMusic), report: { lines.append($0) })
        #expect(lines.all == ["Apple Music is not running, not scripted",
                              "Spotify is running, pause script sent"])
        #expect(actuator.calls == [.runAppleScript(Self.spotifyScript, timeout: 10)])
    }

    @Test("reports a failed script with its reason, naming the player instead of its bundle ID")
    @MainActor
    func reportsFailure() async {
        let actuator = FakeSystemActuator(runningBundleIDs: ["com.apple.Music", "com.spotify.client"],
                                          failingScriptMarker: "com.apple.Music",
                                          scriptError: .failed("Can’t get application id \"com.apple.Music\""))
        let lines = ReportedLines()
        await #expect(throws: ActionError.self) {
            try await performer(actuator: actuator).perform(item(.pauseMusic), report: { lines.append($0) })
        }
        #expect(lines.all == [
            "Apple Music is running, pause script failed: Can’t get application id \"Apple Music\"",
            "Spotify is running, pause script sent",
        ])
    }

    @Test("reports that no supported player is running")
    @MainActor
    func reportsNoPlayer() async throws {
        let lines = ReportedLines()
        try await performer().perform(item(.pauseMusic), report: { lines.append($0) })
        #expect(lines.all == ["Apple Music is not running, not scripted", "Spotify is not running, not scripted",
                              "No supported player is running"])
    }

    @Test("takes no parameters and has a display name; its time limit is one script timeout per player")
    func metadata() throws {
        let handler = try #require(performer().handler(for: .pauseMusic))
        #expect(handler.name == "Pause Music")
        try handler.validate([[:]])
        #expect(handler.timeLimit([[:]]) == 20)
        #expect(PauseMusicAction.scriptTimeout <= ActionItem.maximumTimeout)
    }
}

// MARK: - Shell script

@Suite("Shell script action")
struct ShellScriptActionTests {
    @Test("runs command via /bin/sh -c with default timeout")
    func runsCommand() async throws {
        let runner = FakeCommandRunner(results: ["echo hi": .exited(0)])
        try await performer(runner: runner).perform(item(.shellScript, ["command": "echo hi"]))
        #expect(runner.calls.count == 1)
        #expect(runner.calls.first?.executable == "/bin/sh")
        #expect(runner.calls.first?.arguments == ["-c", "echo hi"])
        #expect(runner.calls.first?.timeout == ShellScriptAction.defaultTimeout)
    }

    @Test("timeout parameter overrides default")
    func customTimeout() async throws {
        let runner = FakeCommandRunner(results: ["sleep 1": .exited(0)])
        try await performer(runner: runner).perform(item(.shellScript, ["command": "sleep 1", "timeout": "12.5"]))
        #expect(runner.calls.first?.timeout == 12.5)
    }

    @Test("the longest allowed timeout is accepted")
    func maximumTimeout() async throws {
        let runner = FakeCommandRunner(results: ["sleep 1": .exited(0)])
        try await performer(runner: runner).perform(item(.shellScript, ["command": "sleep 1", "timeout": "3600"]))
        #expect(runner.calls.first?.timeout == ActionItem.maximumTimeout)
        #expect(ActionItem.maximumTimeout == 3600)
    }

    @Test("nonzero exit throws exitStatus")
    func nonzeroExit() async {
        let runner = FakeCommandRunner(results: ["false": .exited(3)])
        await #expect(throws: ActionError.exitStatus(3)) {
            try await performer(runner: runner).perform(item(.shellScript, ["command": "false"]))
        }
    }

    @Test("timeout throws timedOut")
    func timeout() async {
        let runner = FakeCommandRunner(results: ["sleep 100": .timedOut])
        await #expect(throws: ActionError.timedOut) {
            try await performer(runner: runner).perform(item(.shellScript, ["command": "sleep 100"]))
        }
    }

    @Test("launch failure throws failed")
    func launchFailure() async {
        let runner = FakeCommandRunner(results: ["x": .failed("boom")])
        await #expect(throws: ActionError.failed("boom")) {
            try await performer(runner: runner).perform(item(.shellScript, ["command": "x"]))
        }
    }
}

// MARK: - Workspace actuator

@Suite("Workspace system actuator")
struct WorkspaceSystemActuatorTests {
    @Test("AppleScript runs out of process through osascript with the timeout")
    func appleScriptUsesOsascript() async throws {
        let runner = FakeCommandRunner(results: ["beep": .exited(0)])
        try await WorkspaceSystemActuator(runner: runner).runAppleScript("beep", timeout: 7)
        #expect(runner.calls.count == 1)
        #expect(runner.calls.first?.executable == "/usr/bin/osascript")
        #expect(runner.calls.first?.arguments == ["-e", "beep"])
        #expect(runner.calls.first?.timeout == 7)
    }

    @Test("a failing AppleScript is reported with what osascript printed")
    func appleScriptErrorText() async {
        let runner = FakeCommandRunner(
            results: ["error \"boom\" number 42": .exited(1)],
            errorOutputs: ["error \"boom\" number 42": "6:12: execution error: boom (42)\n"])
        await #expect(throws: ActionError.failed("6:12: execution error: boom (42)")) {
            try await WorkspaceSystemActuator(runner: runner).runAppleScript("error \"boom\" number 42", timeout: 5)
        }
    }

    @Test("a hung AppleScript is reported as timed out, a failing one by its exit status")
    func appleScriptFailures() async {
        let runner = FakeCommandRunner(results: [
            "delay 30": .timedOut, "error 1": .exited(1), "broken": .failed("no osascript"),
        ])
        let actuator = WorkspaceSystemActuator(runner: runner)
        await #expect(throws: ActionError.timedOut) {
            try await actuator.runAppleScript("delay 30", timeout: 5)
        }
        await #expect(throws: ActionError.exitStatus(1)) {
            try await actuator.runAppleScript("error 1", timeout: 5)
        }
        await #expect(throws: ActionError.failed("no osascript")) {
            try await actuator.runAppleScript("broken", timeout: 5)
        }
    }
}
