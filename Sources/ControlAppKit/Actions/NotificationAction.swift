import Foundation

/// Posts a user notification. Parameters: `title`; optional `body`.
public struct NotificationAction: ActionHandler {
    public let type: ActionType = .notification
    public let name = "Notification"

    private let actuator: any SystemControlActuator

    public init(actuator: any SystemControlActuator) {
        self.actuator = actuator
    }

    public func validate(_ objects: [[String: String]]) throws {
        let parameter = objects.singleObject
        _ = try parameter.requiredParameter("title")
    }

    public func perform(_ objects: [[String: String]]) async throws {
        let parameter = objects.singleObject
        let title = try parameter.requiredParameter("title")
        let body = parameter["body"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        try await actuator.postNotification(title: title, body: body)
    }
}
