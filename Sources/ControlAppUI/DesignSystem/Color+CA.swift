import AppKit
import SwiftUI
import ControlAppKit

public extension Color {
    /// SwiftUI colour for a ControlApp palette token.
    init(_ token: CAColorToken) {
        let rgb = token.rgb
        self.init(.sRGB, red: rgb.redUnit, green: rgb.greenUnit, blue: rgb.blueUnit, opacity: 1)
    }

    /// Colour that resolves to `light` in Aqua and `dark` in Dark Aqua appearances.
    static func ca(light: CAColorToken, dark: CAColorToken) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let token = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            let rgb = token.rgb
            return NSColor(srgbRed: rgb.redUnit, green: rgb.greenUnit, blue: rgb.blueUnit, alpha: 1)
        })
    }

    /// Colour of a 1.2.0 theme role; follows the system appearance (Aqua / Dark Aqua).
    static func ca(_ role: CATheme.Role) -> Color {
        CAColorCache.roles[role] ?? dynamic(light: role.rgb(for: .light), dark: role.rgb(for: .dark))
    }

    /// Readable context tint of a palette token (for rings, dots and chips); follows the appearance.
    static func caTint(_ token: CAColorToken) -> Color {
        CAColorCache.tints[token] ?? dynamic(light: token.contextTint(for: .light), dark: token.contextTint(for: .dark))
    }

    /// Colour resolved per appearance; both values are parsed once, up front.
    fileprivate static func dynamic(light: CARGB, dark: CARGB) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let resolved = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: resolved.redUnit, green: resolved.greenUnit, blue: resolved.blueUnit, alpha: 1)
        })
    }
}

/// One dynamic colour per theme role and per context tint, built once (views ask for them on every render).
private enum CAColorCache {
    static let roles: [CATheme.Role: Color] = Dictionary(uniqueKeysWithValues: CATheme.Role.allCases.map {
        ($0, Color.dynamic(light: $0.rgb(for: .light), dark: $0.rgb(for: .dark)))
    })
    static let tints: [CAColorToken: Color] = Dictionary(uniqueKeysWithValues: CAColorToken.allCases.map {
        ($0, Color.dynamic(light: $0.contextTint(for: .light), dark: $0.contextTint(for: .dark)))
    })
}

public extension CAPaint {
    /// Shape style for this paint; `.inherited` keeps the surrounding foreground style.
    var shapeStyle: AnyShapeStyle {
        switch self {
        case .token(let token): AnyShapeStyle(Color(token))
        case .tinted(let token, let opacity): AnyShapeStyle(Color(token).opacity(opacity))
        case .role(let role): AnyShapeStyle(Color.ca(role))
        case .roleTinted(let role, let opacity): AnyShapeStyle(Color.ca(role).opacity(opacity))
        case .clear: AnyShapeStyle(Color.clear)
        case .inherited: AnyShapeStyle(.foreground)
        }
    }
}

public extension View {
    /// Applies a paint as foreground style; `.inherited` leaves the environment's style untouched.
    @ViewBuilder
    func caForeground(_ paint: CAPaint) -> some View {
        if paint == .inherited {
            self
        } else {
            foregroundStyle(paint.shapeStyle)
        }
    }
}

public extension Animation {
    /// ControlApp transition: ease-in-out with a token duration.
    static func ca(_ duration: CADuration) -> Animation {
        .easeInOut(duration: duration.seconds)
    }
}

public extension AnyTransition {
    /// Modal enter: slide up and fade in (0.25 s ease-in-out).
    static var caModal: AnyTransition {
        .offset(y: CASpacing.xl.value).combined(with: .opacity).animation(.ca(.normal))
    }

    /// Dropdown open: slide down from above and fade in.
    static var caDropdown: AnyTransition {
        .offset(y: -CASpacing.s.value).combined(with: .opacity).animation(.ca(.fast))
    }
}

public extension EnvironmentValues {
    /// Forces hover/focus visuals on ControlApp components; used by the snapshot tool,
    /// where no pointer or keyboard focus exists.
    @Entry var caPreviewInteraction: Bool = false
}
