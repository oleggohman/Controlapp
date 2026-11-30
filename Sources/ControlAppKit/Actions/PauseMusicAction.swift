import Foundation

/// Pauses Apple Music and Spotify, whichever runs. No parameters.
///
/// A player is only scripted when `SystemActuator.isApplicationRunning` reports it running, so a missing
/// app never reaches the AppleScript compiler and the script never launches it; the script repeats the
/// check against a quit between the two steps. A failing player does not stop the others: all failures
/// are reported at the end as one `failed` error. Each script needs Automation permission for its app.
public struct PauseMusicAction: ActionHandler {
    /// Seconds each pause script may run; the first run can wait on the Automation consent prompt.
    /// Fixed (no `timeout` parameter) and within `ActionItem.maximumTimeout`.
    public static let scriptTimeout: TimeInterval = 10

    /// Supported players in the order they are paused.
    static let players: [(bundleID: String, name: String)] = [
        ("com.apple.Music", "Apple Music"),
        ("com.spotify.client", "Spotify"),
    ]

    public let type: ActionType = .pauseMusic
    public let name = "Pause Music"

    private let actuator: any SystemActuator

    public init(actuator: any SystemActuator) {
        self.actuator = actuator
    }

    public func validate(_ objects: [[String: String]]) throws {}

    /// Worst case: every player runs and each script uses its whole timeout.
    public func timeLimit(_ objects: [[String: String]]) -> TimeInterval? {
        Self.scriptTimeout * Double(Self.players.count)
    }

    public func perform(_ objects: [[String: String]]) async throws {
        var failures: [String] = []
        for player in Self.players where await actuator.isApplicationRunning(bundleID: player.bundleID) {
            do {
                try await actuator.runAppleScript(Self.pauseScript(bundleID: player.bundleID),
                                                  timeout: Self.scriptTimeout)
            } catch {
                failures.append("\(player.name): \(Self.namingPlayers(Self.reason(error)))")
            }
        }
        if !failures.isEmpty {
            throw ActionError.failed("Could not pause " + failures.joined(separator: "; "))
        }
    }

    /// AppleScript that pauses `bundleID` only while it runs (never launches it).
    static func pauseScript(bundleID: String) -> String {
        "if application id \"\(bundleID)\" is running then tell application id \"\(bundleID)\" to pause"
    }

    /// `text` with every player's bundle ID (any letter case) replaced by its name: script errors can name apps
    /// by bundle ID.
    static func namingPlayers(_ text: String) -> String {
        players.reduce(text) {
            $0.replacingOccurrences(of: $1.bundleID, with: $1.name, options: .caseInsensitive)
        }
    }

    private static func reason(_ error: any Error) -> String {
        switch error as? ActionError {
        case .failed(let message): return message
        case .timedOut: return "timed out"
        case .exitStatus(let status): return "exit status \(status)"
        case .invalidParameter(let key): return "invalid parameter \(key)"
        case .unknownType(let type): return "unknown action type \(type.rawValue)"
        case nil: return error.localizedDescription
        }
    }
}
