import Foundation
import Testing
@testable import ControlAppKit

// MARK: - Fakes

/// Records every system-control call; holds a fake mute state; optionally fails all calls with `error`.
final class FakeSystemControlActuator: SystemControlActuator, @unchecked Sendable {
    enum Call: Hashable {
        case speak(String)
        case isOutputMuted
        case setOutputMuted(Bool)
        case postNotification(title: String, body: String)
        case setDesktopImage(URL)
        case setWiFiPower(Bool)
    }

    private let lock = NSLock()
    private var _calls: [Call] = []
    private var muted: Bool
    private let error: ActionError?

    init(muted: Bool = false, failingWith error: ActionError? = nil) {
        self.muted = muted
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

    func speak(_ text: String) async throws { try record(.speak(text)) }

    func isOutputMuted() async throws -> Bool {
        try record(.isOutputMuted)
        return lock.withLock { muted }
    }

    func setOutputMuted(_ muted: Bool) async throws {
        try record(.setOutputMuted(muted))
        lock.withLock { self.muted = muted }
    }

    func postNotification(title: String, body: String) async throws {
        try record(.postNotification(title: title, body: body))
    }

    func setDesktopImage(_ url: URL) async throws { try record(.setDesktopImage(url)) }
    func setWiFiPower(_ on: Bool) async throws { try record(.setWiFiPower(on)) }
}

private func item(_ type: ActionType, _ parameter: [String: String] = [:]) -> ActionItem {
    ActionItem(type: type, objects: [parameter], contextID: UUID())
}

private func performer(_ actuator: FakeSystemControlActuator) -> ActionPerformer {
    ActionPerformer(handlers: ActionPerformer.systemActions(actuator: actuator))
}

// MARK: - Registry

@Suite("System action registry")
struct SystemActionRegistryTests {
    @Test("system actions register all five types")
    func registeredTypes() {
        let types = performer(FakeSystemControlActuator()).registeredTypes
        #expect(Set(types) == [.speak, .mute, .notification, .desktopBackground, .wifiPower])
    }

    @Test("standard performer registers app and system actions")
    func standardPerformer() {
        let performer = ActionPerformer.standard(
            actuator: FakeSystemActuator(),
            runner: FakeCommandRunner(),
            systemActuator: FakeSystemControlActuator()
        )
        #expect(Set(performer.registeredTypes) == [
            .openApplication, .quitApplication, .openURL, .shellScript, .appleScript, .pauseMusic,
            .speak, .mute, .notification, .desktopBackground, .wifiPower,
        ])
        #expect(performer.registeredTypes.count == 11)
    }

    @Test("display names")
    func names() {
        let performer = performer(FakeSystemControlActuator())
        #expect(performer.handler(for: .speak)?.name == "Speak")
        #expect(performer.handler(for: .mute)?.name == "Mute")
        #expect(performer.handler(for: .notification)?.name == "Notification")
        #expect(performer.handler(for: .desktopBackground)?.name == "Desktop Background")
        #expect(performer.handler(for: .wifiPower)?.name == "Wi-Fi Power")
    }
}

// MARK: - Actions

@Suite("System actions")
struct SystemActionsTests {
    @Test("speak passes text through")
    func speak() async throws {
        let actuator = FakeSystemControlActuator()
        try await performer(actuator).perform(item(.speak, ["text": "Hello, office"]))
        #expect(actuator.calls == [.speak("Hello, office")])
    }

    @Test("mute on / off sets the state without reading it",
          arguments: [("on", true), ("off", false), (" ON ", true), ("Off", false)])
    func muteOnOff(state: String, expected: Bool) async throws {
        let actuator = FakeSystemControlActuator()
        try await performer(actuator).perform(item(.mute, ["state": state]))
        #expect(actuator.calls == [.setOutputMuted(expected)])
    }

    @Test("mute toggle inverts the current state", arguments: [false, true])
    func muteToggle(current: Bool) async throws {
        let actuator = FakeSystemControlActuator(muted: current)
        try await performer(actuator).perform(item(.mute, ["state": "toggle"]))
        #expect(actuator.calls == [.isOutputMuted, .setOutputMuted(!current)])
    }

    @Test("notification posts title and body")
    func notification() async throws {
        let actuator = FakeSystemControlActuator()
        try await performer(actuator).perform(item(.notification, ["title": "Home", "body": "Welcome back"]))
        #expect(actuator.calls == [.postNotification(title: "Home", body: "Welcome back")])
    }

    @Test("notification body is optional")
    func notificationWithoutBody() async throws {
        let actuator = FakeSystemControlActuator()
        try await performer(actuator).perform(item(.notification, ["title": "Home"]))
        #expect(actuator.calls == [.postNotification(title: "Home", body: "")])
    }

    @Test("desktop background uses absolute file URL")
    func desktopBackground() async throws {
        let actuator = FakeSystemControlActuator()
        try await performer(actuator).perform(item(.desktopBackground, ["path": " /Library/Desktop Pictures/a.heic "]))
        #expect(actuator.calls == [.setDesktopImage(URL(fileURLWithPath: "/Library/Desktop Pictures/a.heic"))])
    }

    @Test("desktop background expands tilde")
    func desktopBackgroundTilde() async throws {
        let actuator = FakeSystemControlActuator()
        try await performer(actuator).perform(item(.desktopBackground, ["path": "~/Pictures/w.png"]))
        let expected = URL(fileURLWithPath: NSString(string: "~/Pictures/w.png").expandingTildeInPath)
        #expect(actuator.calls == [.setDesktopImage(expected)])
        #expect(expected.path.hasPrefix("/"))
    }

    @Test("Wi-Fi power on / off", arguments: [("on", true), ("off", false)])
    func wifiPower(state: String, expected: Bool) async throws {
        let actuator = FakeSystemControlActuator()
        try await performer(actuator).perform(item(.wifiPower, ["state": state]))
        #expect(actuator.calls == [.setWiFiPower(expected)])
    }

    @Test("invalid parameters throw invalidParameter and do not touch the actuator",
          arguments: [
              (ActionType.speak, [String: String](), "text"),
              (.speak, ["text": "  "], "text"),
              (.mute, [:], "state"),
              (.mute, ["state": "loud"], "state"),
              (.notification, [:], "title"),
              (.notification, ["title": " ", "body": "x"], "title"),
              (.desktopBackground, [:], "path"),
              (.desktopBackground, ["path": "relative/image.png"], "path"),
              (.desktopBackground, ["path": "/Users/me/Pictures/"], "path"),
              (.wifiPower, [:], "state"),
              (.wifiPower, ["state": "toggle"], "state"),
          ])
    func invalidParameter(type: ActionType, parameter: [String: String], key: String) async {
        let actuator = FakeSystemControlActuator()
        let performer = performer(actuator)
        #expect(throws: ActionError.invalidParameter(key)) {
            try performer.validate(item(type, parameter))
        }
        await #expect(throws: ActionError.invalidParameter(key)) {
            try await performer.perform(item(type, parameter))
        }
        #expect(actuator.calls.isEmpty)
    }

    @Test("actuator errors propagate")
    func actuatorFailure() async {
        let actuator = FakeSystemControlActuator(failingWith: .failed("no Wi-Fi interface"))
        await #expect(throws: ActionError.failed("no Wi-Fi interface")) {
            try await performer(actuator).perform(item(.wifiPower, ["state": "on"]))
        }
    }
}

@Suite("Speech timeout")
struct SpeechTimeoutTests {
    @Test("short texts get the minimum allowance, long texts one that grows with their length")
    func allowance() {
        #expect(SpeakAction.speechTimeout(for: "") == 30)
        #expect(SpeakAction.speechTimeout(for: "Welcome home") == 30)
        // Digits are spoken as whole words, so a short text can take long.
        #expect(SpeakAction.speechTimeout(for: String(repeating: "7", count: 100)) == 50)
        let long = String(repeating: "word ", count: 200)
        #expect(SpeakAction.speechTimeout(for: long) == 500)
    }

    @Test("the speak and script handlers report their own time limit")
    func handlerTimeLimits() {
        let system = performer(FakeSystemControlActuator())
        #expect(system.timeLimit(for: item(.speak, ["text": "Hi"])) == 30)
        #expect(system.timeLimit(for: item(.mute, ["state": "on"])) == nil)
        let apps = ActionPerformer(handlers: ActionPerformer.appActions(
            actuator: FakeSystemActuator(), runner: FakeCommandRunner()))
        #expect(apps.timeLimit(for: item(.shellScript, ["command": "true"])) == 5)
        #expect(apps.timeLimit(for: item(.shellScript, ["command": "true", "timeout": "90"])) == 90)
        #expect(apps.timeLimit(for: item(.appleScript, ["script": "beep", "timeout": "120"])) == 120)
        #expect(apps.timeLimit(for: item(.pauseMusic)) == 20)
        #expect(apps.timeLimit(for: item(.openURL, ["url": "https://example.com"])) == nil)
    }
}

/// Thread-safe flag for tests.
private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var _isSet = false
    var isSet: Bool { lock.withLock { _isSet } }
    func set() { lock.withLock { _isSet = true } }
}

@Suite("Timeout race")
struct TimeoutTests {
    private struct Failure: Error, Hashable {}

    @Test("an operation that finishes in time returns its value")
    func finishesInTime() async throws {
        #expect(try await withTimeout(5) { 42 } == 42)
    }

    @Test("an error of the operation is passed on")
    func operationError() async {
        await #expect(throws: Failure()) {
            try await withTimeout(5) { throw Failure() }
        }
    }

    @Test("an operation that outlasts the timeout is abandoned and cancelled")
    func expires() async {
        let cancelled = Flag()
        let start = Date()
        await #expect(throws: TimeoutExpired()) {
            try await withTimeout(0.05) {
                do {
                    try await Task.sleep(for: .seconds(1))
                } catch {
                    cancelled.set()
                }
            }
        }
        #expect(Date().timeIntervalSince(start) < 0.9)
        try? await Task.sleep(for: .milliseconds(100))
        #expect(cancelled.isSet)
    }

    @Test("absurd timeouts do not trap")
    func hugeTimeout() async throws {
        #expect(try await withTimeout(1e19) { "ok" } == "ok")
        #expect(try await withTimeout(.infinity) { "ok" } == "ok")
    }
}
