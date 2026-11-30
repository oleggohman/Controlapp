import Foundation

/// Launches applications in row order. Objects: `bundleID`, optional `name` (see `ApplicationActions`).
public struct OpenApplicationAction: ActionHandler {
    public let type: ActionType = .openApplication
    public let name = "Open Application"

    private let actuator: any SystemActuator
    private let perAppTimeout: TimeInterval
    private let applicationName: ApplicationNameResolver

    public init(
        actuator: any SystemActuator, perAppTimeout: TimeInterval = ApplicationActions.defaultPerAppTimeout,
        applicationName: @escaping ApplicationNameResolver = ApplicationActions.storedName
    ) {
        self.actuator = actuator
        self.perAppTimeout = perAppTimeout
        self.applicationName = applicationName
    }

    public func validate(_ objects: [[String: String]]) throws {
        _ = try ApplicationActions.bundleIDs(objects)
    }

    public func timeLimit(_ objects: [[String: String]]) -> TimeInterval? {
        ApplicationActions.timeLimit(objects, perAppTimeout: perAppTimeout)
    }

    public func perform(_ objects: [[String: String]]) async throws {
        try await ApplicationActions.perform(
            objects, verb: "open", perAppTimeout: perAppTimeout, applicationName: applicationName
        ) { [actuator] bundleID in
            try await actuator.openApplication(bundleID: bundleID)
        }
    }
}
