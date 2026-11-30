import Foundation
import Synchronization

/// Outcome of running an external command.
public enum CommandResult: Hashable, Sendable {
    case exited(Int32)
    /// Killed because it ran longer than the timeout.
    case timedOut
    /// Could not be launched.
    case failed(String)
}

/// Runs external programs. Arguments are passed directly (no shell parsing).
public protocol CommandRunner: Sendable {
    func run(executable: String, arguments: [String], timeout: TimeInterval) async -> CommandResult
}

/// `CommandRunner` backed by `Process`. Output is discarded; the process is killed (SIGKILL) on timeout.
public struct ProcessCommandRunner: CommandRunner {
    public init() {}

    public func run(executable: String, arguments: [String], timeout: TimeInterval) async -> CommandResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice

        // Set once the timeout fired, so termination is reported as a timeout rather than a signal exit.
        let timedOut = Mutex(false)

        return await withCheckedContinuation { continuation in
            process.terminationHandler = { finished in
                let didTimeOut = timedOut.withLock { $0 }
                continuation.resume(returning: didTimeOut ? .timedOut : .exited(finished.terminationStatus))
            }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                continuation.resume(returning: .failed(error.localizedDescription))
                return
            }
            let pid = process.processIdentifier
            DispatchQueue.global().asyncAfter(deadline: .now() + max(0, timeout)) {
                guard process.isRunning else { return }
                timedOut.withLock { $0 = true }
                kill(pid, SIGKILL)
            }
        }
    }
}
