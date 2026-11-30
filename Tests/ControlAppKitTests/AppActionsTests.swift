import Foundation
import Testing
@testable import ControlAppKit

// MARK: - Fakes

/// Records every actuator call; optionally fails all calls with `error`.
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

    init(failingWith error: ActionError? = nil) {
        self.error = error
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

    func openApplication(bundleID: String) async throws { try record(.openApplication(bundleID)) }
    func openURL(_ url: URL) async throws { try record(.openURL(url)) }
    func quitApplication(bundleID: String) async throws { try record(.quitApplication(bundleID)) }
    func runAppleScript(_ source: String, timeout: TimeInterval) async throws {
        try record(.runAppleScript(source, timeout: timeout))
    }
}

private func item(_ type: ActionType, _ parameter: [String: String] = [:]) -> ActionItem {
    ActionItem(type: type, parameter: parameter, contextID: UUID())
}

private func performer(
    actuator: FakeSystemActuator = FakeSystemActuator(),
    runner: FakeCommandRunner = FakeCommandRunner()
) -> ActionPerformer {
    ActionPerformer(handlers: ActionPerformer.appActions(actuator: actuator, runner: runner))
}

// MARK: - Registry

@Suite("Action performer registry")
struct ActionPerformerRegistryTests {
    @Test("app actions register all five types")
    func registeredTypes() {
        let types = performer().registeredTypes
        #expect(Set(types) == [.openApplication, .openURL, .quitApplication, .shellScript, .appleScript])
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

    @Test("actuator errors propagate")
    func actuatorFailure() async {
        let actuator = FakeSystemActuator(failingWith: .failed("no such app"))
        await #expect(throws: ActionError.failed("no such app")) {
            try await performer(actuator: actuator).perform(item(.openApplication, ["bundleID": "com.example.none"]))
        }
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
