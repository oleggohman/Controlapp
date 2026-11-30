import AppKit
import SwiftUI
import ControlPlaneKit

public extension Color {
    /// SwiftUI colour for a CloudZone palette token.
    init(_ token: CZColorToken) {
        let rgb = token.rgb
        self.init(.sRGB, red: rgb.redUnit, green: rgb.greenUnit, blue: rgb.blueUnit, opacity: 1)
    }

    /// Colour that resolves to `light` in Aqua and `dark` in Dark Aqua appearances.
    static func cz(light: CZColorToken, dark: CZColorToken) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let token = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            let rgb = token.rgb
            return NSColor(srgbRed: rgb.redUnit, green: rgb.greenUnit, blue: rgb.blueUnit, alpha: 1)
        })
    }

    // MARK: Semantic aliases (light value is the design system's; dark is our adaptation)

    /// Default page / card surface.
    static let czSurface = Color.cz(light: .white, dark: .darkBlue)
    /// Light content area (`secondary-background`).
    static let czSecondarySurface = Color.cz(light: .paleBlue, dark: .mutedBlue)
    /// Brand dark surface (`primary-background`); dark in both appearances.
    static let czBrandSurface = Color(CZColorToken.darkBlue)
    /// Default body text.
    static let czText = Color.cz(light: .black, dark: .white)
    /// Secondary text.
    static let czSecondaryText = Color.cz(light: .mediumGray, dark: .lightGray)
    /// Captions, hints, placeholders.
    static let czCaption = Color.cz(light: .lightGray, dark: .mediumBlue)
    /// Subtle borders and separators.
    static let czBorder = Color.cz(light: .ghostGray, dark: .mutedBlue)
    /// Error text.
    static let czDangerText = Color(CZColorToken.red)
}

public extension CZPaint {
    /// Shape style for this paint; `.inherited` keeps the surrounding foreground style.
    var shapeStyle: AnyShapeStyle {
        switch self {
        case .token(let token): AnyShapeStyle(Color(token))
        case .tinted(let token, let opacity): AnyShapeStyle(Color(token).opacity(opacity))
        case .clear: AnyShapeStyle(Color.clear)
        case .inherited: AnyShapeStyle(.foreground)
        }
    }
}

public extension View {
    /// Applies a paint as foreground style; `.inherited` leaves the environment's style untouched.
    @ViewBuilder
    func czForeground(_ paint: CZPaint) -> some View {
        if paint == .inherited {
            self
        } else {
            foregroundStyle(paint.shapeStyle)
        }
    }
}

public extension Animation {
    /// CloudZone transition: ease-in-out with a token duration.
    static func cz(_ duration: CZDuration) -> Animation {
        .easeInOut(duration: duration.seconds)
    }
}

public extension AnyTransition {
    /// Modal enter: slide up and fade in (0.25 s ease-in-out).
    static var czModal: AnyTransition {
        .offset(y: CZSpacing.xl.value).combined(with: .opacity).animation(.cz(.normal))
    }

    /// Dropdown open: slide down from above and fade in.
    static var czDropdown: AnyTransition {
        .offset(y: -CZSpacing.s.value).combined(with: .opacity).animation(.cz(.fast))
    }
}

public extension EnvironmentValues {
    /// Forces hover/focus visuals on CloudZone components; used by the snapshot tool,
    /// where no pointer or keyboard focus exists.
    @Entry var czPreviewInteraction: Bool = false
}
