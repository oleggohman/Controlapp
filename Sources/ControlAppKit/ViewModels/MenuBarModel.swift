import Foundation
import Observation

/// One item of the "Force context" submenu.
public struct MenuBarForceEntry: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var iconColor: CAColorToken
    /// 0 for roots.
    public var depth: Int
    /// Name indented by depth (menus offer no indentation level in SwiftUI).
    public var title: String
    public var isActive: Bool
    /// Forced manually; shown with a checkmark.
    public var isForced: Bool
}

/// Backs the menu-bar extra: label (icon colour + title), header with the active contexts,
/// "Force context" entries, sticky and switching toggles, "Evaluate now" and "Check for Updates…"
/// ("Update Available (x.y.z)…" while an update found in the background waits).
@MainActor
@Observable
public final class MenuBarModel {
    /// SF Symbol of the app icon's glyph. The menu bar itself shows a dot in the active context's colour
    /// (see `MenuBarLabel`).
    public static let iconSystemName = "switch.2"
    /// Indent per tree level in the force submenu.
    public static let indentUnit = "    "

    @ObservationIgnored public let coordinator: ControlAppCoordinator
    /// Shared with the General pane; nil disables "Check for Updates…".
    @ObservationIgnored public let updates: UpdatesSettingsModel?

    public init(coordinator: ControlAppCoordinator, updates: UpdatesSettingsModel? = nil) {
        self.coordinator = coordinator
        self.updates = updates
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

    // MARK: Force context

    public var forceEntries: [MenuBarForceEntry] {
        let active = coordinator.activeContextIDs
        let forced = coordinator.forcedContextIDs
        return ContextOption.options(for: tree).compactMap { option in
            guard let item = tree.context(option.id) else { return nil }
            return MenuBarForceEntry(
                id: item.id,
                name: item.name,
                iconColor: item.iconColor,
                depth: option.depth,
                title: String(repeating: Self.indentUnit, count: option.depth) + item.name,
                isActive: active.contains(item.id),
                isForced: forced.contains(item.id)
            )
        }
    }

    // MARK: Rings

    /// Rings shown in the panel before "More contexts…".
    public static let ringLimit = 6

    public let contextsHeaderTitle = "CONTEXTS"
    public let moreContextsTitle = "More contexts…"
    public let hintText = "Tap a ring to force that context."

    /// The first `ringLimit` contexts in pre-order; state and labels come from the outline model.
    public var ringEntries: [ContextRingEntry] {
        ContextOutlineModel(coordinator: coordinator).ringEntries(limit: Self.ringLimit).visible
    }

    /// The contexts past the rings, as force entries for the "More contexts…" list.
    public var overflowEntries: [MenuBarForceEntry] {
        let overflowIDs = Set(ContextOutlineModel(coordinator: coordinator)
            .ringEntries(limit: Self.ringLimit).overflow.map(\.id))
        return forceEntries.filter { overflowIDs.contains($0.id) }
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

    public var switchingToggleTitle: String {
        isSwitchingEnabled ? "Disable automatic switching" : "Enable automatic switching"
    }

    public func toggleSwitching() {
        coordinator.setSwitchingEnabled(!isSwitchingEnabled)
    }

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
