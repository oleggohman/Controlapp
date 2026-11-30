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

    /// The name to show for a running app: its localized name, else its bundle's file name, else "Unknown
    /// application" — never its bundle ID.
    static func displayName(localizedName: String?, bundleURL: URL?) -> String {
        let candidates = [localizedName, bundleURL?.deletingPathExtension().lastPathComponent]
        return candidates.lazy
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty } ?? ApplicationCatalog.unknownName
    }

    @MainActor
    private static func app(_ application: NSRunningApplication) -> RunningApp? {
        guard let bundleID = application.bundleIdentifier, !bundleID.isEmpty else { return nil }
        return RunningApp(bundleID: bundleID,
                          name: displayName(localizedName: application.localizedName,
                                            bundleURL: application.bundleURL),
                          isRegular: application.activationPolicy == .regular)
    }
}
