import Foundation

/// Opens a URL with its default handler. Parameters: `url` (absolute, with scheme).
public struct OpenURLAction: ActionHandler {
    public let type: ActionType = .openURL
    public let name = "Open URL"

    private let actuator: any SystemActuator

    public init(actuator: any SystemActuator) {
        self.actuator = actuator
    }

    public func validate(_ objects: [[String: String]]) throws {
        let parameter = objects.singleObject
        _ = try Self.url(parameter)
    }

    public func perform(_ objects: [[String: String]]) async throws {
        let parameter = objects.singleObject
        try await actuator.openURL(Self.url(parameter))
    }

    private static func url(_ parameter: [String: String]) throws -> URL {
        let text = try parameter.requiredParameter("url")
        // Require a scheme so "example.com" is not treated as a relative path.
        guard let url = URL(string: text), let scheme = url.scheme, !scheme.isEmpty else {
            throw ActionError.invalidParameter("url")
        }
        return url
    }
}
