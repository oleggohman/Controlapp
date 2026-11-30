import AppKit
import Foundation

/// An application process as seen by the workspace.
public struct RunningApp: Hashable, Sendable {
    public var bundleID: String
    /// Localized display name.
    public var name: String
    /// `true` for ordinary apps (Dock icon, menu bar); `false` for agents and background-only processes.
    public var isRegular: Bool

    public init(bundleID: String, name: String, isRegular: Bool = true) {
        self.bundleID = bundleID
        self.name = name
        self.isRegular = isRegular
    }
}

/// Reads which applications run and which one is frontmost.
public protocol WorkspaceProbe: Sendable {
    /// All running applications that have a bundle identifier.
    func runningApplications() async -> [RunningApp]
    /// The application receiving key events, if any.
    func frontmostApplication() async -> RunningApp?
}

/// `WorkspaceProbe` backed by `NSWorkspace`. Thin adapter, not unit-tested.
public struct NSWorkspaceProbe: WorkspaceProbe {
    public init() {}

    public func runningApplications() async -> [RunningApp] {
        await MainActor.run {
            NSWorkspace.shared.runningApplications.compactMap(Self.app)
        }
    }

    public func frontmostApplication() async -> RunningApp? {
        await MainActor.run {
            NSWorkspace.shared.frontmostApplication.flatMap(Self.app)
        }
    }

    @MainActor
    private static func app(_ application: NSRunningApplication) -> RunningApp? {
        guard let bundleID = application.bundleIdentifier, !bundleID.isEmpty else { return nil }
        return RunningApp(bundleID: bundleID,
                          name: application.localizedName ?? bundleID,
                          isRegular: application.activationPolicy == .regular)
    }
}
