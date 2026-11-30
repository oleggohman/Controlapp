import Foundation

/// Runs a shell command line with `/bin/sh -c`, killing it on timeout.
///
/// Parameters: `command`; optional `timeout` in seconds (> 0, at most 3600, default 5). Nonzero exit throws
/// `exitStatus`, expiry throws `timedOut`.
public struct ShellScriptAction: ActionHandler {
    public static let defaultTimeout: TimeInterval = 5

    public let type: ActionType = .shellScript
    public let name = "Shell Script"

    private let runner: any CommandRunner

    public init(runner: any CommandRunner) {
        self.runner = runner
    }

    public func validate(_ objects: [[String: String]]) throws {
        let parameter = objects.singleObject
        _ = try Self.arguments(parameter)
    }

    public func timeLimit(_ objects: [[String: String]]) -> TimeInterval? {
        try? objects.singleObject.timeoutParameter(default: Self.defaultTimeout)
    }

    public func perform(_ objects: [[String: String]]) async throws {
        let parameter = objects.singleObject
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
        return (command, try parameter.timeoutParameter(default: defaultTimeout))
    }
}
