import SwiftUI
import ControlAppKit

/// The application icon, drawn on the macOS icon grid: a `1024`-unit canvas holding a centred
/// rounded square (824 units, 185-unit continuous corners) with a soft drop shadow. Every metric
/// is a fraction of `edge`, so each iconset size renders natively instead of being downsampled.
/// Colours are fixed palette tokens (never adaptive), so the icon is the same in light and dark.
public struct AppIconView: View {
    /// Canvas edge length in points (one point = one pixel when rendered at scale 1).
    public let edge: CGFloat

    public init(edge: CGFloat) {
        self.edge = edge
    }

    /// Small renders get a heavier glyph so the switch shapes stay legible at 32–64 px.
    /// At 16 px a heavy outline closes the gaps, so the glyph grows instead and stays bold.
    var glyphWeight: Font.Weight {
        if edge <= 16 { return .bold }
        return edge <= 64 ? .heavy : .semibold
    }

    /// Glyph point size on the 1024-unit grid.
    var glyphUnits: CGFloat {
        edge <= 16 ? 580 : 440
    }

    public var body: some View {
        let unit = edge / 1024
        let tile = RoundedRectangle(cornerRadius: 185 * unit, style: .continuous)
        ZStack {
            tile
                .fill(Color(CAColorToken.darkBlue))
                .overlay(
                    tile.fill(
                        LinearGradient(
                            colors: [Color(CAColorToken.blue), Color(CAColorToken.purple)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .opacity(0.35)
                )
                .overlay(
                    // Hairline top highlight, as on Apple's own icons.
                    tile.strokeBorder(Color(CAColorToken.white).opacity(0.12), lineWidth: max(1, 6 * unit))
                )
                .shadow(color: Color(CAColorToken.black).opacity(0.3), radius: 14 * unit, x: 0, y: 10 * unit)
            Image(systemName: MenuBarModel.iconSystemName)
                .font(.system(size: glyphUnits * unit, weight: glyphWeight))
                .foregroundStyle(Color(CAColorToken.white))
        }
        .frame(width: 824 * unit, height: 824 * unit)
        .frame(width: edge, height: edge)
    }
}
