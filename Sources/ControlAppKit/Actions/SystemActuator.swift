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
    /// Compiles and runs AppleScript `source`.
    func runAppleScript(_ source: String) async throws
}

/// `SystemActuator` backed by `NSWorkspace`, `NSRunningApplication` and `NSAppleScript`. Thin adapter, not unit-tested.
public struct WorkspaceSystemActuator: SystemActuator {
    public init() {}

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

    public func runAppleScript(_ source: String) async throws {
        // NSAppleScript is not thread-safe; run it on the main actor.
        let message: String? = await MainActor.run {
            guard let script = NSAppleScript(source: source) else { return "Invalid AppleScript" }
            var errorInfo: NSDictionary?
            script.executeAndReturnError(&errorInfo)
            guard let errorInfo else { return nil }
            return errorInfo[NSAppleScript.errorMessage] as? String ?? "AppleScript failed"
        }
        if let message { throw ActionError.failed(message) }
    }
}
