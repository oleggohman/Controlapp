import AppKit
import Foundation

/// Side effects on apps and the workspace used by app actions. Errors are `ActionError`.
public protocol SystemActuator: Sendable {
    /// Launches (or activates) the application with `bundleID`.
    func openApplication(bundleID: String) async throws
    /// Opens `url` with its default handler.
    func openURL(_ url: URL) async throws
    /// Asks every running instance of `bundleID` to quit; no-op if none runs.
    func quitApplication(bundleID: String) async throws
    /// Compiles and runs AppleScript `source`, stopping it after `timeout` seconds. A script error throws
    /// `failed` with the script's error message (`exitStatus` when there is none).
    func runAppleScript(_ source: String, timeout: TimeInterval) async throws
    /// Whether an application with `bundleID` currently runs.
    func isApplicationRunning(bundleID: String) async -> Bool
}

/// `SystemActuator` backed by `NSWorkspace`, `NSRunningApplication` and `/usr/bin/osascript`. The
/// workspace calls are thin adapters and not unit-tested.
public struct WorkspaceSystemActuator: SystemActuator {
    private let runner: any CommandRunner

    public init(runner: any CommandRunner = ProcessCommandRunner()) {
        self.runner = runner
    }

    public func openApplication(bundleID: String) async throws {
        guard let url = await MainActor.run(body: {
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        }) else {
            throw ActionError.failed("No application with bundle ID \(bundleID)")
        }
        do {
            _ = try await NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        } catch {
            throw ActionError.failed(error.localizedDescription)
        }
    }

    public func openURL(_ url: URL) async throws {
        let opened = await MainActor.run { NSWorkspace.shared.open(url) }
        guard opened else { throw ActionError.failed("Could not open \(url.absoluteString)") }
    }

    public func quitApplication(bundleID: String) async throws {
        await MainActor.run {
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) {
                app.terminate()
            }
        }
    }

    public func isApplicationRunning(bundleID: String) async -> Bool {
        await MainActor.run {
            !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
        }
    }

    /// Runs the script in an `osascript` process rather than in-process with `NSAppleScript`, which has to
    /// run on the main thread and cannot be interrupted: a script that waits (`delay`, a dialog, an app
    /// that does not answer) would freeze the UI and all evaluation. The process is killed on timeout.
    /// A script error is reported with the message `osascript` printed.
    public func runAppleScript(_ source: String, timeout: TimeInterval) async throws {
        let output = await runner.runCapturingErrorOutput(
            executable: "/usr/bin/osascript", arguments: ["-e", source], timeout: timeout)
        switch output.result {
        case .exited(0): return
        case .exited(let status):
            let message = output.errorOutput.trimmingCharacters(in: .whitespacesAndNewlines)
            throw message.isEmpty ? ActionError.exitStatus(status) : ActionError.failed(message)
        case .timedOut: throw ActionError.timedOut
        case .failed(let reason): throw ActionError.failed(reason)
        }
    }
}
