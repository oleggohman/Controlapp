import Foundation
import Observation

/// Backs the menu-bar panel: label (icon colour + title), status lines with the active contexts, context rings
/// and the "More contexts…" overflow, sticky and switching toggles, "Evaluate now" and "Check for Updates…"
/// ("Update Available (x.y.z)…" while an update found in the background waits).
@MainActor
@Observable
public final class MenuBarModel {
    /// SF Symbol of the app icon's glyph. The menu bar itself shows a dot in the active context's colour
    /// (see `MenuBarLabel`).
    public static let iconSystemName = "switch.2"

    @ObservationIgnored public let coordinator: ControlAppCoordinator
    /// Shared with the General pane; nil disables "Check for Updates…".
    @ObservationIgnored public let updates: UpdatesSettingsModel?
    /// Derives the rings; reads the coordinator's observed state, so views still refresh.
    @ObservationIgnored private let outline: ContextOutlineModel

    public init(coordinator: ControlAppCoordinator, updates: UpdatesSettingsModel? = nil) {
        self.coordinator = coordinator
        self.updates = updates
        outline = ContextOutlineModel(coordinator: coordinator)
    }

    private var tree: ContextTree { coordinator.tree }

    /// Active contexts in tree pre-order.
    private var activeOptions: [ContextOption] {
        let active = coordinator.activeContextIDs
        return ContextOption.options(for: tree).filter { active.contains($0.id) }
    }

    // MARK: Label

    public var showsIcon: Bool {
        coordinator.settings.menuBarDisplay != .nameOnly
    }

    /// Text next to the icon; nil when the setting is "icon only".
    public var title: String? {
        guard coordinator.settings.menuBarDisplay != .iconOnly else { return nil }
        let names = activeOptions.map(\.name)
        return names.isEmpty ? "No context" : names.joined(separator: ", ")
    }

    /// Colour of the first active context (tree order); nil (template icon) when none is active.
    public var iconColor: CAColorToken? {
        activeOptions.first.flatMap { tree.context($0.id)?.iconColor }
    }

    // MARK: Header

    /// Disabled lines at the top of the menu.
    public var headerLines: [String] {
        let forced = coordinator.forcedContextIDs
        var lines = activeOptions.map { option in
            "Active: \(option.title)" + (forced.contains(option.id) ? " (forced)" : "")
        }
        if lines.isEmpty {
            lines = ["No active context"]
        }
        if !coordinator.settings.enableSwitching {
            lines.append("Automatic switching is off")
        }
        return lines
    }

    // MARK: Rings

    public let contextsHeaderTitle = "CONTEXTS"
    public let moreContextsTitle = "More contexts…"
    public let hintText = "Tap a ring to force that context."
    /// Shown instead of the rings when there are no contexts.
    public let noContextsText = "No contexts"
    /// VoiceOver hint of a ring.
    public let ringAccessibilityHint = "Forces this context"

    /// The first `ContextOutlineModel.ringLimit` contexts in pre-order as rings (`visible`), the rest for the
    /// "More contexts…" list (`overflow`); state and labels come from the outline model. Builds the entries on
    /// every read, so a view reads it once per render.
    public var rings: ContextRingEntries {
        outline.ringEntries(limit: ContextOutlineModel.ringLimit)
    }

    public func force(_ contextID: UUID) {
        coordinator.forceContext(contextID)
    }

    // MARK: Sticky

    public var stickForcedContexts: Bool {
        get { coordinator.stickForcedContexts }
        set { coordinator.stickForcedContexts = newValue }
    }

    public let stickyTitle = "Stick forced contexts"

    /// "Holding Office" while sticky is on and a context is forced; nil otherwise.
    public var stickyCaption: String? {
        let forced = coordinator.forcedContextIDs
        guard coordinator.stickForcedContexts, !forced.isEmpty else { return nil }
        let names = ContextOption.options(for: tree).filter { forced.contains($0.id) }.map(\.name)
        return "Holding \(names.joined(separator: ", "))"
    }

    // MARK: Switching

    public var isSwitchingEnabled: Bool {
        coordinator.settings.enableSwitching
    }

    /// Label of the Auto pill in the panel header.
    public let autoTitle = "Auto"

    /// VoiceOver value of the Auto pill.
    public var autoAccessibilityValue: String {
        isSwitchingEnabled ? "On" : "Off"
    }

    public var switchingToggleTitle: String {
        isSwitchingEnabled ? "Disable automatic switching" : "Enable automatic switching"
    }

    public func toggleSwitching() {
        coordinator.setSwitchingEnabled(!isSwitchingEnabled)
    }

    public let evaluateTitle = "Evaluate now"
    public let openWindowTitle = "Open ControlApp"
    public let quitTitle = "Quit ControlApp"

    /// Re-evaluates the rules immediately.
    public func evaluateNow() async {
        await coordinator.tick()
    }

    // MARK: Updates

    /// Names the update a background check found; choosing the item then brings its alert forward.
    public var checkForUpdatesTitle: String {
        if let version = updates?.pendingUpdateVersion {
            return "Update Available (\(version))…"
        }
        return "Check for Updates…"
    }

    /// False while a check or an update session is in progress, or without an updater.
    public var canCheckForUpdates: Bool {
        updates?.canCheckForUpdates ?? false
    }

    /// Starts a user-initiated check; does nothing while a check is not possible.
    public func checkForUpdates() {
        updates?.checkForUpdates()
    }
}
