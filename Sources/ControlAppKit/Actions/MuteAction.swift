import Foundation

/// Mutes, unmutes or toggles the default output device. Parameters: `state` (`on`, `off`, `toggle`;
/// case-insensitive). `on` means muted.
public struct MuteAction: ActionHandler {
    public let type: ActionType = .mute
    public let name = "Mute"

    private let actuator: any SystemControlActuator

    public init(actuator: any SystemControlActuator) {
        self.actuator = actuator
    }

    public func validate(_ objects: [[String: String]]) throws {
        let parameter = objects.singleObject
        _ = try Self.state(parameter)
    }

    public func perform(_ objects: [[String: String]]) async throws {
        let parameter = objects.singleObject
        switch try Self.state(parameter) {
        case "on": try await actuator.setOutputMuted(true)
        case "off": try await actuator.setOutputMuted(false)
        default: try await actuator.setOutputMuted(!actuator.isOutputMuted())
        }
    }

    private static func state(_ parameter: [String: String]) throws -> String {
        try parameter.choiceParameter("state", allowed: ["on", "off", "toggle"])
    }
}
