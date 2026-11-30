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

/// Outcome of a command together with what it wrote to standard error.
public struct CommandOutput: Hashable, Sendable {
    public var result: CommandResult
    /// The first `ProcessCommandRunner.errorOutputLimit` bytes of standard error, decoded as UTF-8.
    public var errorOutput: String

    public init(result: CommandResult, errorOutput: String = "") {
        self.result = result
        self.errorOutput = errorOutput
    }
}

/// Runs external programs. Arguments are passed directly (no shell parsing).
public protocol CommandRunner: Sendable {
    /// Runs the program and discards everything it prints.
    func run(executable: String, arguments: [String], timeout: TimeInterval) async -> CommandResult
    /// Like `run`, but keeps the beginning of standard error so a failure can be explained.
    func runCapturingErrorOutput(executable: String, arguments: [String], timeout: TimeInterval) async -> CommandOutput
}

public extension CommandRunner {
    /// Default: nothing is captured.
    func runCapturingErrorOutput(
        executable: String, arguments: [String], timeout: TimeInterval
    ) async -> CommandOutput {
        CommandOutput(result: await run(executable: executable, arguments: arguments, timeout: timeout))
    }
}

/// `CommandRunner` backed by `Process`. Output is discarded, except for the beginning of standard error
/// when asked for; the process is killed (SIGKILL) on timeout.
public struct ProcessCommandRunner: CommandRunner {
    /// Most bytes of standard error kept by `runCapturingErrorOutput`; the rest is read and thrown away.
    public static let errorOutputLimit = 4096

    public init() {}

    public func run(executable: String, arguments: [String], timeout: TimeInterval) async -> CommandResult {
        await run(executable: executable, arguments: arguments, timeout: timeout, errorCapture: nil).result
    }

    public func runCapturingErrorOutput(
        executable: String, arguments: [String], timeout: TimeInterval
    ) async -> CommandOutput {
        await run(executable: executable, arguments: arguments, timeout: timeout, errorCapture: ErrorCapture())
    }

    private func run(
        executable: String, arguments: [String], timeout: TimeInterval, errorCapture: ErrorCapture?
    ) async -> CommandOutput {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errorCapture?.pipe ?? FileHandle.nullDevice

        // Set once the timeout fired, so termination is reported as a timeout rather than a signal exit.
        let timedOut = Mutex(false)

        return await withCheckedContinuation { continuation in
            process.terminationHandler = { finished in
                let didTimeOut = timedOut.withLock { $0 }
                continuation.resume(returning: CommandOutput(
                    result: didTimeOut ? .timedOut : .exited(finished.terminationStatus),
                    errorOutput: errorCapture?.finish() ?? ""))
            }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                _ = errorCapture?.finish()
                continuation.resume(returning: CommandOutput(result: .failed(error.localizedDescription)))
                return
            }
            errorCapture?.start()
            let pid = process.processIdentifier
            DispatchQueue.global().asyncAfter(deadline: .now() + max(0, timeout)) {
                guard process.isRunning else { return }
                timedOut.withLock { $0 = true }
                kill(pid, SIGKILL)
            }
        }
    }
}

/// Collects what a process writes to standard error: keeps the first `errorOutputLimit` bytes and
/// throws the rest away, so the process never blocks on a full pipe.
final class ErrorCapture: Sendable {
    let pipe = Pipe()
    /// What was read so far, and whether the read end is closed (then nothing may touch its descriptor).
    private let state = Mutex((collected: Data(), closed: false))

    init() {
        // Non-blocking reads: `finish` must not wait for a grandchild that still holds the pipe open.
        let descriptor = pipe.fileHandleForReading.fileDescriptor
        _ = fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL) | O_NONBLOCK)
    }

    /// Starts reading; call once the process runs (it has its own copy of the write end by then).
    /// Does nothing after `finish` (a process that exits at once finishes first): a handler installed
    /// then would never run and keep this object alive.
    func start() {
        try? pipe.fileHandleForWriting.close()
        state.withLock { state in
            guard !state.closed else { return }
            pipe.fileHandleForReading.readabilityHandler = { [self] handle in
                if drain() {
                    handle.readabilityHandler = nil
                }
            }
        }
    }

    /// Stops reading, closes the pipe and returns what was collected, decoded leniently as UTF-8.
    func finish() -> String {
        pipe.fileHandleForReading.readabilityHandler = nil
        _ = drain()
        return state.withLock { state in
            // Close now rather than when the pipe is released: the runner's timeout block keeps the
            // process, and with it this pipe, alive until its deadline.
            if !state.closed {
                state.closed = true
                // Again, under the lock: `start` may have installed the handler since the reset above.
                pipe.fileHandleForReading.readabilityHandler = nil
                try? pipe.fileHandleForWriting.close()
                try? pipe.fileHandleForReading.close()
            }
            return String(decoding: state.collected, as: UTF8.self)
        }
    }

    /// Reads everything available right now; returns true at end of file or once the pipe is closed.
    private func drain() -> Bool {
        state.withLock { state in
            // A readability callback may still be under way when `finish` closes the pipe.
            guard !state.closed else { return true }
            let descriptor = pipe.fileHandleForReading.fileDescriptor
            var buffer = [UInt8](repeating: 0, count: 4096)
            while true {
                let count = read(descriptor, &buffer, buffer.count)
                if count == 0 { return true }
                if count < 0 {
                    if errno == EINTR { continue }
                    // EAGAIN (nothing to read for now) or a real error: either way stop for this round.
                    return false
                }
                let room = ProcessCommandRunner.errorOutputLimit - state.collected.count
                if room > 0 {
                    state.collected.append(contentsOf: buffer.prefix(min(count, room)))
                }
            }
        }
    }
}
