import Foundation

/// Launches an application. Parameters: `bundleID`.
public struct OpenApplicationAction: ActionHandler {
    public let type: ActionType = .openApplication
    public let name = "Open Application"

    private let actuator: any SystemActuator

    public init(actuator: any SystemActuator) {
        self.actuator = actuator
    }

    public func validate(_ parameter: [String: String]) throws {
        _ = try parameter.requiredParameter("bundleID")
    }

    public func perform(_ parameter: [String: String]) async throws {
        try await actuator.openApplication(bundleID: parameter.requiredParameter("bundleID"))
    }
}
