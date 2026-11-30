import Foundation

/// Posts a user notification. Parameters: `title`; optional `body`.
public struct NotificationAction: ActionHandler {
    public let type: ActionType = .notification
    public let name = "Notification"

    private let actuator: any SystemControlActuator

    public init(actuator: any SystemControlActuator) {
        self.actuator = actuator
    }

    public func validate(_ parameter: [String: String]) throws {
        _ = try parameter.requiredParameter("title")
    }

    public func perform(_ parameter: [String: String]) async throws {
        let title = try parameter.requiredParameter("title")
        let body = parameter["body"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        try await actuator.postNotification(title: title, body: body)
    }
}
