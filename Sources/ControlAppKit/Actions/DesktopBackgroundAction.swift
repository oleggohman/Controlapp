import Foundation

/// Sets the desktop picture on every screen. Parameters: `path` (absolute or `~`-prefixed path to an
/// image file, not a directory). Whether the file exists is checked when performing, by the actuator.
public struct DesktopBackgroundAction: ActionHandler {
    public let type: ActionType = .desktopBackground
    public let name = "Desktop Background"

    private let actuator: any SystemControlActuator

    public init(actuator: any SystemControlActuator) {
        self.actuator = actuator
    }

    public func validate(_ objects: [[String: String]]) throws {
        let parameter = objects.singleObject
        _ = try Self.url(parameter)
    }

    public func perform(_ objects: [[String: String]]) async throws {
        let parameter = objects.singleObject
        try await actuator.setDesktopImage(Self.url(parameter))
    }

    private static func url(_ parameter: [String: String]) throws -> URL {
        let raw = try parameter.requiredParameter("path")
        // Tilde expansion drops a trailing slash, so check the raw value: a trailing slash names a folder.
        // Relative paths would resolve against the app's working directory.
        let path = NSString(string: raw).expandingTildeInPath
        guard path.hasPrefix("/"), !raw.hasSuffix("/") else {
            throw ActionError.invalidParameter("path")
        }
        return URL(fileURLWithPath: path, isDirectory: false)
    }
}
