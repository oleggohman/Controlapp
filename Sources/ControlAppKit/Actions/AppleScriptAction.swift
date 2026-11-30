import Foundation

/// Runs AppleScript source, stopping it on timeout.
///
/// Parameters: `script`; optional `timeout` in seconds (> 0, at most 3600, default 5). A script error throws
/// `failed` with the error message (`exitStatus` when there is none), expiry throws `timedOut`.
public struct AppleScriptAction: ActionHandler {
    public static let defaultTimeout: TimeInterval = 5

    public let type: ActionType = .appleScript
    public let name = "AppleScript"

    private let actuator: any SystemActuator

    public init(actuator: any SystemActuator) {
        self.actuator = actuator
    }

    public func validate(_ parameter: [String: String]) throws {
        _ = try parameter.requiredParameter("script")
        _ = try parameter.timeoutParameter(default: Self.defaultTimeout)
    }

    public func timeLimit(_ parameter: [String: String]) -> TimeInterval? {
        try? parameter.timeoutParameter(default: Self.defaultTimeout)
    }

    public func perform(_ parameter: [String: String]) async throws {
        // Pass the script untrimmed: only blank scripts are rejected.
        _ = try parameter.requiredParameter("script")
        let timeout = try parameter.timeoutParameter(default: Self.defaultTimeout)
        try await actuator.runAppleScript(parameter["script"] ?? "", timeout: timeout)
    }
}
