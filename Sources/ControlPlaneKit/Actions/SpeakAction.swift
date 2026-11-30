import Foundation

/// Speaks text with the system voice. Parameters: `text`.
public struct SpeakAction: ActionHandler {
    public let type: ActionType = .speak
    public let name = "Speak"

    private let actuator: any SystemControlActuator

    public init(actuator: any SystemControlActuator) {
        self.actuator = actuator
    }

    public func validate(_ parameter: [String: String]) throws {
        _ = try parameter.requiredParameter("text")
    }

    public func perform(_ parameter: [String: String]) async throws {
        try await actuator.speak(parameter.requiredParameter("text"))
    }
}
