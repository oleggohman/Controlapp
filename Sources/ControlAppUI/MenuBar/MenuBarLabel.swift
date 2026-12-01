import AppKit
import SwiftUI
import ControlAppKit

public extension MainWindow {
    /// Scene ID of the main window, for `openWindow(id:)`.
    static let sceneID = "main"
}

/// Menu-bar label: a filled dot in the active context's fixed colour (template when none is active)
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

    /// The status-bar glyph: a filled dot. The menu bar renders template images monochrome, so a
    /// coloured dot must be a non-template palette image. The tint is the token's fixed colour, not a
    /// dynamic one: the menu bar's appearance can differ from the windows'.
    static func icon(color: CAColorToken?) -> NSImage {
        let name = "circle.fill"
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
