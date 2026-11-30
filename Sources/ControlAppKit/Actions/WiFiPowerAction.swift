import Foundation

/// Turns the Wi-Fi radio on or off. Parameters: `state` (`on` or `off`; case-insensitive).
public struct WiFiPowerAction: ActionHandler {
    public let type: ActionType = .wifiPower
    public let name = "Wi-Fi Power"

    private let actuator: any SystemControlActuator

    public init(actuator: any SystemControlActuator) {
        self.actuator = actuator
    }

    public func validate(_ objects: [[String: String]]) throws {
        let parameter = objects.singleObject
        _ = try Self.on(parameter)
    }

    public func perform(_ objects: [[String: String]]) async throws {
        let parameter = objects.singleObject
        try await actuator.setWiFiPower(Self.on(parameter))
    }

    private static func on(_ parameter: [String: String]) throws -> Bool {
        try parameter.choiceParameter("state", allowed: ["on", "off"]) == "on"
    }
}
