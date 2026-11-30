import AppKit
import SwiftUI
import ControlAppKit

public extension MainWindow {
    /// Scene ID of the main window, for `openWindow(id:)`.
    static let sceneID = "main"
}

/// Menu of the menu-bar extra (`.menu` style): active contexts, Force context, sticky and switching
/// toggles, Evaluate now, Check for Updates…, Open ControlApp… and Quit.
public struct MenuBarContent: View {
    @Bindable private var model: MenuBarModel
    @Environment(\.openWindow) private var openWindow

    public init(model: MenuBarModel) {
        self.model = model
    }

    public var body: some View {
        ForEach(model.headerLines, id: \.self) { line in
            Text(line)
        }
        Divider()
        Menu("Force context") {
            let entries = model.forceEntries
            if entries.isEmpty {
                Text("No contexts")
            }
            ForEach(entries) { entry in
                Toggle(entry.title, isOn: Binding(
                    get: { entry.isForced },
                    set: { _ in model.force(entry.id) }
                ))
            }
        }
        Toggle(model.stickyTitle, isOn: $model.stickForcedContexts)
        if let caption = model.stickyCaption {
            Text(caption)
        }
        Button(model.switchingToggleTitle) {
            model.toggleSwitching()
        }
        Button("Evaluate now") {
            Task { await model.evaluateNow() }
        }
        .keyboardShortcut("e")
        Divider()
        Button(model.checkForUpdatesTitle) {
            // A menu-bar app is not active; bring it forward so Sparkle's dialog shows on top.
            NSApp.activate()
            model.checkForUpdates()
        }
        .disabled(!model.canCheckForUpdates)
        Button("Open ControlApp…") {
            openWindow(id: MainWindow.sceneID)
            NSApp.activate()
        }
        .keyboardShortcut(",")
        Button("Quit ControlApp") {
            NSApplication.shared.terminate(nil)
        }
        .keyboardShortcut("q")
    }
}

/// Menu-bar label: SF Symbol tinted with the active context's colour (template when none is active)
/// and, per `Settings.menuBarDisplay`, the active context names.
public struct MenuBarLabel: View {
    private let model: MenuBarModel

    public init(model: MenuBarModel) {
        self.model = model
    }

    public var body: some View {
        HStack(spacing: CASpacing.xxs.value) {
            if model.showsIcon {
                Image(nsImage: Self.icon(color: model.iconColor))
            }
            if let title = model.title {
                Text(title)
            }
        }
    }

    /// The status-bar icon. The menu bar renders template images monochrome, so a coloured icon
    /// must be a non-template palette image.
    static func icon(color: CAColorToken?) -> NSImage {
        let name = MenuBarModel.iconSystemName
        let base = NSImage(systemSymbolName: name, accessibilityDescription: "ControlApp") ?? NSImage()
        guard let color else {
            base.isTemplate = true
            return base
        }
        let rgb = color.rgb
        let nsColor = NSColor(srgbRed: rgb.redUnit, green: rgb.greenUnit, blue: rgb.blueUnit, alpha: 1)
        let tinted = base.withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [nsColor])) ?? base
        tinted.isTemplate = false
        return tinted
    }
}

/// Static stand-in for the menu (label plus items as rows), so the snapshot tool can render it:
/// a real `.menu`-style MenuBarExtra only exists as an NSMenu at runtime.
public struct MenuBarPreview: View {
    private let model: MenuBarModel

    public init(model: MenuBarModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            MenuBarLabel(model: model)
                .padding(.horizontal, CASpacing.s.value)
                .padding(.vertical, CASpacing.xxs.value)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .background(Color.caBorder)
            VStack(alignment: .leading, spacing: 2) {
                ForEach(model.headerLines, id: \.self) { line in
                    row(line, enabled: false)
                }
                separator
                row("Force context", trailing: "chevron.right")
                ForEach(model.forceEntries) { entry in
                    row(entry.title, checked: entry.isForced, inset: true)
                }
                row(model.stickyTitle, checked: model.stickForcedContexts)
                if let caption = model.stickyCaption {
                    row(caption, enabled: false)
                }
                row(model.switchingToggleTitle)
                row("Evaluate now", shortcut: "⌘E")
                separator
                row(model.checkForUpdatesTitle, enabled: model.canCheckForUpdates)
                row("Open ControlApp…", shortcut: "⌘,")
                row("Quit ControlApp", shortcut: "⌘Q")
            }
            .padding(CASpacing.xxs.value)
        }
        .frame(width: 300)
        .background(Color.caSurface)
        .clipShape(RoundedRectangle(cornerRadius: CARadius.xs.value, style: .continuous))
        .padding(CASpacing.s.value)
    }

    private var separator: some View {
        Rectangle()
            .fill(Color.caBorder)
            .frame(height: 1)
            .padding(.vertical, CASpacing.xxs.value)
    }

    private func row(
        _ title: String, enabled: Bool = true, checked: Bool = false, inset: Bool = false,
        shortcut: String? = nil, trailing: String? = nil
    ) -> some View {
        HStack(spacing: CASpacing.xxs.value) {
            Image(systemName: "checkmark")
                .font(.system(size: 11, weight: .semibold))
                .opacity(checked ? 1 : 0)
                .frame(width: 14)
            Text(title)
                .padding(.leading, inset ? CASpacing.s.value : 0)
            Spacer(minLength: CASpacing.s.value)
            if let shortcut {
                Text(shortcut).foregroundStyle(Color.caSecondaryText)
            }
            if let trailing {
                Image(systemName: trailing).font(.system(size: 10, weight: .semibold))
            }
        }
        .font(.system(size: 13))
        .foregroundStyle(enabled ? Color.caText : Color.caSecondaryText)
        .padding(.horizontal, CASpacing.xxs.value)
        .padding(.vertical, 3)
    }
}
