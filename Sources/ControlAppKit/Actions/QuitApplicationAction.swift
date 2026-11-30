import Foundation

/// Quits an application if it runs. Parameters: `bundleID`.
public struct QuitApplicationAction: ActionHandler {
    public let type: ActionType = .quitApplication
    public let name = "Quit Application"

    private let actuator: any SystemActuator

    public init(actuator: any SystemActuator) {
        self.actuator = actuator
    }

    public func validate(_ objects: [[String: String]]) throws {
        // TODO(task 8): validate every app; today only the first object is used.
        let parameter = objects.first ?? [:]
        _ = try parameter.requiredParameter("bundleID")
    }

    public func perform(_ objects: [[String: String]]) async throws {
        // TODO(task 8): perform every app in order; today only the first object is used.
        let parameter = objects.first ?? [:]
        try await actuator.quitApplication(bundleID: parameter.requiredParameter("bundleID"))
    }
}
