import AppKit
import SwiftUI
import ControlAppKit

/// Window-style menu-bar panel: CONTEXTS header with the Auto pill, the active contexts (and "Automatic
/// switching is off"), a grid of tappable context rings, "More contexts…", the hint, "Stick forced contexts"
/// and the command rows.
/// Every command first closes the panel (its own `NSWindow`), then activates the app, then runs.
public struct MenuBarPanel: View {
    @Bindable private var model: MenuBarModel
    @Environment(\.openWindow) private var openWindow
    @State private var window = WindowHandle()

    private static let columns = Array(repeating: GridItem(.flexible(), spacing: CASpacing.xs.value), count: 3)

    public init(model: MenuBarModel) {
        self.model = model
    }

    public var body: some View {
        let rings = model.rings
        VStack(alignment: .leading, spacing: CASpacing.s.value) {
            header
            statusLines
            ringGrid(rings.visible)
            if !rings.overflow.isEmpty {
                moreContexts(rings.overflow)
            }
            Text(model.hintText)
                .font(.system(size: 12))
                .foregroundStyle(Color.ca(.secondaryText))
            stickyRow
            Rectangle().fill(Color.ca(.separator)).frame(height: 1)
            commands
        }
        .padding(CASpacing.s.value)
        .frame(width: 300)
        .background(Color.ca(.panelSunken))
        .background(WindowAccessor(handle: window))
        // Escape closes the panel.
        .onExitCommand { window.close() }
    }

    // MARK: Header

    private var header: some View {
        HStack {
            Text(model.contextsHeaderTitle)
                .font(.system(size: 11, weight: .bold))
                .tracking(0.66)
                .foregroundStyle(Color.ca(.secondaryText))
            Spacer()
            Button {
                model.toggleSwitching()
            } label: {
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color.ca(model.isSwitchingEnabled ? .accent : .tertiaryText))
                        .frame(width: 6, height: 6)
                    Text(model.autoTitle)
                        .font(.system(size: 11, weight: .bold))
                }
                .foregroundStyle(Color.ca(model.isSwitchingEnabled ? .accentText : .secondaryText))
                .padding(.horizontal, 9)
                .frame(height: 22)
                .background(Capsule().fill(Color.ca(model.isSwitchingEnabled ? .accentSoft : .panel)))
                .overlay(Capsule().strokeBorder(
                    Color.ca(model.isSwitchingEnabled ? .accentSoftBorder : .border), lineWidth: 1))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.switchingToggleTitle)
            .accessibilityValue(model.isSwitchingEnabled ? "On" : "Off")
            .accessibilityAddTraits(.isToggle)
            .help(model.switchingToggleTitle)
        }
    }

    /// Which contexts are active (with their path, "(forced)") and whether automatic switching is off; the
    /// only place to read this with an icon-only menu bar and the active context among the overflow.
    private var statusLines: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(model.headerLines, id: \.self) { line in
                Text(line)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.ca(.secondaryText))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Rings

    @ViewBuilder
    private func ringGrid(_ entries: [ContextRingEntry]) -> some View {
        if entries.isEmpty {
            Text("No contexts")
                .font(.system(size: 12))
                .foregroundStyle(Color.ca(.secondaryText))
                .frame(maxWidth: .infinity)
                .padding(.vertical, CASpacing.s.value)
        } else {
            LazyVGrid(columns: Self.columns, spacing: CASpacing.xs.value) {
                ForEach(entries) { entry in
                    RingTile(entry: entry) { model.force(entry.id) }
                }
            }
        }
    }

    /// The contexts past the rings; choosing one forces it, like a ring. Active ones are checked.
    private func moreContexts(_ entries: [ContextRingEntry]) -> some View {
        Menu {
            ForEach(entries) { entry in
                Toggle(entry.indentedName, isOn: Binding(
                    get: { entry.isActive },
                    set: { _ in model.force(entry.id) }
                ))
            }
        } label: {
            HStack {
                Text(model.moreContextsTitle)
                Spacer()
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
            }
            .font(.system(size: 13))
            .foregroundStyle(Color.ca(.text))
            .padding(.horizontal, CASpacing.xs.value)
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: CARadius.xs.value, style: .continuous).fill(Color.ca(.panel)))
            .overlay(RoundedRectangle(cornerRadius: CARadius.xs.value, style: .continuous)
                .strokeBorder(Color.ca(.border), lineWidth: 1))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
    }

    // MARK: Sticky

    private var stickyRow: some View {
        VStack(alignment: .leading, spacing: 2) {
            Toggle(model.stickyTitle, isOn: $model.stickForcedContexts)
                .toggleStyle(.caSwitch)
                .font(.system(size: 13))
            if let caption = model.stickyCaption {
                Text(caption)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.ca(.secondaryText))
            }
        }
    }

    // MARK: Commands

    private var commands: some View {
        VStack(spacing: 0) {
            PanelCommandRow(title: "Evaluate now", shortcut: "⌘E") {
                // Keeps the panel open: the rings show the result.
                Task { await model.evaluateNow() }
            }
            .keyboardShortcut("e")
            PanelCommandRow(title: "Open ControlApp", shortcut: "⌘,") {
                run { openWindow(id: MainWindow.sceneID) }
            }
            .keyboardShortcut(",")
            PanelCommandRow(title: model.checkForUpdatesTitle, shortcut: nil, isEnabled: model.canCheckForUpdates) {
                run { model.checkForUpdates() }
            }
            PanelCommandRow(title: "Quit ControlApp", shortcut: "⌘Q", secondary: true) {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
        }
    }

    /// Close the panel, bring the app forward (a menu-bar app is not active, so Sparkle's dialog and the
    /// main window would open behind other apps), then run the action.
    private func run(_ action: () -> Void) {
        window.close()
        NSApp.activate()
        action()
    }
}

/// One context ring in its context tint with its name; the active one sits on accent-soft. The tooltip and
/// the accessibility value give the ancestor path, so equal names under different parents stay apart.
private struct RingTile: View {
    let entry: ContextRingEntry
    let onTap: () -> Void

    private var highlighted: Bool { entry.isActive }

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 6) {
                ConfidenceRing(
                    value: entry.confidence,
                    tint: Color.caTint(entry.iconColor),
                    spec: .menuPanel,
                    accessibilityLabel: entry.accessibilityLabel)
                Text(entry.name)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.ca(.text))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.ca(highlighted ? .accentSoft : .panel)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.ca(highlighted ? .accentSoftBorder : .border), lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(entry.accessibilityLabel)
        .accessibilityValue(entry.title)
        .accessibilityHint("Forces this context")
        .accessibilityAddTraits(highlighted ? .isSelected : [])
        .help(entry.helpText)
    }
}

/// A command row: title left, shortcut hint right.
private struct PanelCommandRow: View {
    let title: String
    let shortcut: String?
    var isEnabled = true
    var secondary = false
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer()
                if let shortcut {
                    Text(shortcut).foregroundStyle(Color.ca(.secondaryText))
                }
            }
            .font(.system(size: 13))
            .foregroundStyle(Color.ca(secondary ? .secondaryText : .text))
            .padding(.horizontal, 4)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: CARadius.xs.value, style: .continuous)
                .fill(isHovered && isEnabled ? Color.ca(.accentSoft) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.5)
        .onHover { isHovered = $0 }
    }
}
