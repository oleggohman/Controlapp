import Foundation

/// Why an action could not be performed.
public enum ActionError: Error, Hashable, Sendable {
    /// No handler is registered for the action type.
    case unknownType(ActionType)
    /// The named parameter is missing or malformed.
    case invalidParameter(String)
    /// The system refused or the operation failed; carries a human-readable reason.
    case failed(String)
    /// A script ran longer than its timeout and was killed.
    case timedOut
    /// A script finished with a nonzero exit status.
    case exitStatus(Int32)
}

/// Performs one action type. Handlers hold their system dependencies (actuator, runner) and are
/// called off the main actor.
public protocol ActionHandler: Sendable {
    var type: ActionType { get }
    /// Display name.
    var name: String { get }
    /// Throws `ActionError.invalidParameter` when `objects` (the action's parameter sets, see
    /// `ActionItem.objects`) cannot be performed. Never touches the system.
    func validate(_ objects: [[String: String]]) throws
    /// Performs the action. Implementations validate first and throw `ActionError` on failure.
    func perform(_ objects: [[String: String]]) async throws
    /// Longest time `perform` can take for `objects` when the handler stops itself (script timeout,
    /// speech allowance); nil when it sets no limit.
    func timeLimit(_ objects: [[String: String]]) -> TimeInterval?
}

public extension ActionHandler {
    /// Default: no limit of its own.
    func timeLimit(_ objects: [[String: String]]) -> TimeInterval? { nil }
}

/// Receives diagnostic lines from a handler while it runs (see `ActionDiagnostics`). Escaping and
/// `Sendable` because the watchdog runs the work in a task of its own; handlers call it with `await`.
public typealias ActionReport = @Sendable @MainActor (String) -> Void

/// A handler that can say what it is doing while it performs, for the detailed event log. Lines must
/// name apps by name, never by bundle ID.
public protocol ActionDiagnostics: ActionHandler {
    /// Performs the action like `perform(_:)`, calling `report` with a line for each step as it happens,
    /// so lines reported before a failure or a timeout are kept.
    func perform(_ objects: [[String: String]], report: @escaping ActionReport) async throws
}

/// Registry of action handlers keyed by type; the coordinator calls `perform(_:)` for each scheduled action.
public struct ActionPerformer: Sendable {
    private var handlers: [ActionType: any ActionHandler] = [:]
    /// Registration order, so UI lists are stable.
    public private(set) var registeredTypes: [ActionType] = []

    public init(handlers: [any ActionHandler] = []) {
        for handler in handlers {
            register(handler)
        }
    }

    /// Adds `handler`, replacing any handler for the same type.
    public mutating func register(_ handler: any ActionHandler) {
        if handlers[handler.type] == nil {
            registeredTypes.append(handler.type)
        }
        handlers[handler.type] = handler
    }

    public func handler(for type: ActionType) -> (any ActionHandler)? {
        handlers[type]
    }

    /// Checks `item`'s type and parameters without performing it.
    public func validate(_ item: ActionItem) throws {
        guard let handler = handlers[item.type] else { throw ActionError.unknownType(item.type) }
        try handler.validate(item.objects)
    }

    /// Performs `item` now; delays and `enabled` are the caller's concern.
    public func perform(_ item: ActionItem) async throws {
        guard let handler = handlers[item.type] else { throw ActionError.unknownType(item.type) }
        try await handler.perform(item.objects)
    }

    /// Performs `item` now, passing `report` to its handler when the handler gives diagnostics; other
    /// handlers are performed as by `perform(_:)` and report nothing.
    public func perform(_ item: ActionItem, report: @escaping ActionReport) async throws {
        guard let handler = handlers[item.type] else { throw ActionError.unknownType(item.type) }
        if let diagnostics = handler as? any ActionDiagnostics {
            try await diagnostics.perform(item.objects, report: report)
        } else {
            try await handler.perform(item.objects)
        }
    }

    /// The limit `item`'s handler sets itself, if any (see `ActionHandler.timeLimit`).
    public func timeLimit(for item: ActionItem) -> TimeInterval? {
        handlers[item.type]?.timeLimit(item.objects)
    }

    /// Handlers for opening/quitting apps, opening URLs, running scripts and pausing music. Dependencies default to the
    /// real NSWorkspace / Process / osascript adapters; tests inject fakes. `applicationName` names failed apps in
    /// open/quit errors (default: the stored name, else "Unknown application").
    public static func appActions(
        actuator: (any SystemActuator)? = nil,
        runner: (any CommandRunner)? = nil,
        applicationName: @escaping ApplicationNameResolver = ApplicationActions.storedName
    ) -> [any ActionHandler] {
        let runner = runner ?? ProcessCommandRunner()
        let actuator = actuator ?? WorkspaceSystemActuator(runner: runner)
        return [
            OpenApplicationAction(actuator: actuator, applicationName: applicationName),
            QuitApplicationAction(actuator: actuator, applicationName: applicationName),
            OpenURLAction(actuator: actuator),
            ShellScriptAction(runner: runner),
            AppleScriptAction(actuator: actuator),
            PauseMusicAction(actuator: actuator),
        ]
    }

    /// Handlers for speech, output mute, notifications, desktop background and Wi-Fi power. The actuator
    /// defaults to the real AVFoundation / CoreAudio / UserNotifications / NSWorkspace / CoreWLAN adapter.
    public static func systemActions(actuator: (any SystemControlActuator)? = nil) -> [any ActionHandler] {
        let actuator = actuator ?? MacSystemControlActuator()
        return [
            SpeakAction(actuator: actuator),
            MuteAction(actuator: actuator),
            NotificationAction(actuator: actuator),
            DesktopBackgroundAction(actuator: actuator),
            WiFiPowerAction(actuator: actuator),
        ]
    }

    /// A performer with every built-in handler (app actions first, then system actions).
    /// `nil` dependencies use the real adapters.
    public static func standard(
        actuator: (any SystemActuator)? = nil,
        runner: (any CommandRunner)? = nil,
        systemActuator: (any SystemControlActuator)? = nil,
        applicationName: @escaping ApplicationNameResolver = ApplicationActions.storedName
    ) -> ActionPerformer {
        ActionPerformer(
            handlers: appActions(actuator: actuator, runner: runner, applicationName: applicationName)
                + systemActions(actuator: systemActuator)
        )
    }
}

public extension ActionType {
    /// One object per app: `bundleID`, optional `name`.
    static let openApplication: ActionType = "openApplication"
    /// One object per app: `bundleID`, optional `name`.
    static let quitApplication: ActionType = "quitApplication"
    /// Parameter `url` (absolute, with scheme).
    static let openURL: ActionType = "openURL"
    /// Parameters `command` (run with `/bin/sh -c`), optional `timeout` in seconds.
    static let shellScript: ActionType = "shellScript"
    /// Parameters `script` (AppleScript source, run with `osascript`), optional `timeout` in seconds.
    static let appleScript: ActionType = "appleScript"
    /// No parameters: pauses Apple Music and Spotify, whichever runs.
    static let pauseMusic: ActionType = "pauseMusic"
    /// Parameter `text`.
    static let speak: ActionType = "speak"
    /// Parameter `state`: `on`, `off` or `toggle`.
    static let mute: ActionType = "mute"
    /// Parameters `title`, optional `body`.
    static let notification: ActionType = "notification"
    /// Parameter `path` (absolute or `~`-prefixed image file path).
    static let desktopBackground: ActionType = "desktopBackground"
    /// Parameter `state`: `on` or `off`.
    static let wifiPower: ActionType = "wifiPower"
}

extension Array where Element == [String: String] {
    /// The parameters of a single-object action: its first object, empty when there is none.
    var singleObject: [String: String] { first ?? [:] }
}

extension Dictionary where Key == String, Value == String {
    /// The trimmed value for `key`; throws `invalidParameter(key)` when missing or blank.
    func requiredParameter(_ key: String) throws -> String {
        guard let value = self[key]?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            throw ActionError.invalidParameter(key)
        }
        return value
    }

    /// Seconds from the optional `timeout` parameter, `defaultValue` when it is missing or blank; throws
    /// `invalidParameter("timeout")` unless it is a number greater than 0 and at most `ActionItem.maximumTimeout`.
    func timeoutParameter(default defaultValue: TimeInterval) throws -> TimeInterval {
        guard let text = self["timeout"]?.trimmingCharacters(in: .whitespaces), !text.isEmpty else {
            return defaultValue
        }
        guard let timeout = TimeInterval(text), timeout > 0, timeout <= ActionItem.maximumTimeout else {
            throw ActionError.invalidParameter("timeout")
        }
        return timeout
    }

    /// The lowercased, trimmed value for `key` if it is one of `allowed`; otherwise throws `invalidParameter(key)`.
    func choiceParameter(_ key: String, allowed: Set<String>) throws -> String {
        let value = try requiredParameter(key).lowercased()
        guard allowed.contains(value) else { throw ActionError.invalidParameter(key) }
        return value
    }
}
