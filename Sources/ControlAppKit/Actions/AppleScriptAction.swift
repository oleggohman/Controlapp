import Foundation

/// Runs AppleScript source. Parameters: `script`.
public struct AppleScriptAction: ActionHandler {
    public let type: ActionType = .appleScript
    public let name = "AppleScript"

    private let actuator: any SystemActuator

    public init(actuator: any SystemActuator) {
        self.actuator = actuator
    }

    public func validate(_ parameter: [String: String]) throws {
        _ = try parameter.requiredParameter("script")
    }

    public func perform(_ parameter: [String: String]) async throws {
        // Pass the script untrimmed: only blank scripts are rejected.
        _ = try parameter.requiredParameter("script")
        try await actuator.runAppleScript(parameter["script"] ?? "")
    }
}
