import Foundation

/// Runs a shell command line with `/bin/sh -c`, killing it on timeout.
///
/// Parameters: `command`; optional `timeout` in seconds (> 0, default 5). Nonzero exit throws
/// `exitStatus`, expiry throws `timedOut`.
public struct ShellScriptAction: ActionHandler {
    public static let defaultTimeout: TimeInterval = 5

    public let type: ActionType = .shellScript
    public let name = "Shell Script"

    private let runner: any CommandRunner

    public init(runner: any CommandRunner) {
        self.runner = runner
    }

    public func validate(_ parameter: [String: String]) throws {
        _ = try Self.arguments(parameter)
    }

    public func perform(_ parameter: [String: String]) async throws {
        let (command, timeout) = try Self.arguments(parameter)
        switch await runner.run(executable: "/bin/sh", arguments: ["-c", command], timeout: timeout) {
        case .exited(0): return
        case .exited(let status): throw ActionError.exitStatus(status)
        case .timedOut: throw ActionError.timedOut
        case .failed(let reason): throw ActionError.failed(reason)
        }
    }

    private static func arguments(_ parameter: [String: String]) throws -> (command: String, timeout: TimeInterval) {
        let command = try parameter.requiredParameter("command")
        guard let text = parameter["timeout"]?.trimmingCharacters(in: .whitespaces), !text.isEmpty else {
            return (command, defaultTimeout)
        }
        guard let timeout = TimeInterval(text), timeout.isFinite, timeout > 0 else {
            throw ActionError.invalidParameter("timeout")
        }
        return (command, timeout)
    }
}
