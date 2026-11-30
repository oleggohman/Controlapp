import Foundation

/// Quits an application if it runs. Parameters: `bundleID`.
public struct QuitApplicationAction: ActionHandler {
    public let type: ActionType = .quitApplication
    public let name = "Quit Application"

    private let actuator: any SystemActuator

    public init(actuator: any SystemActuator) {
        self.actuator = actuator
    }

    public func validate(_ parameter: [String: String]) throws {
        _ = try parameter.requiredParameter("bundleID")
    }

    public func perform(_ parameter: [String: String]) async throws {
        try await actuator.quitApplication(bundleID: parameter.requiredParameter("bundleID"))
    }
}
