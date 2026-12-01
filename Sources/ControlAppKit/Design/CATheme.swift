import Foundation

/// Semantic colour roles of the 1.2.0 design, with an explicit sRGB value per appearance.
/// The UI layer bridges these to dynamic colours; Kit stays AppKit-free so they can be tested.
public enum CATheme {
    /// System appearance a colour is resolved for (Aqua / Dark Aqua).
    public enum Appearance: String, CaseIterable, Sendable {
        case light
        case dark
    }

    public enum Role: String, CaseIterable, Sendable {
        case windowBackground
        case railBackground
        case panel
        /// Editor body, disabled row.
        case panelSunken
        case border
        case separator
        case text
        case secondaryText
        /// Disabled content only.
        case tertiaryText
        /// Switch on, active ring, links, focus.
        case accent
        /// Accent-coloured text.
        case accentText
        /// Selected rail item, active card.
        case accentSoft
        case accentSoftBorder
        case primaryButton
        case onPrimaryButton
        case ringTrack
        case warningBackground
        case warningBorder
        case warningText
        case warningLink
        case danger
        case switchOff

        /// The role's colour in the given appearance.
        public func rgb(for appearance: Appearance) -> CARGB {
            let pair = hexPair
            return CARGB(hex: appearance == .light ? pair.light : pair.dark)
        }

        private var hexPair: (light: String, dark: String) {
            switch self {
            case .windowBackground: ("#f3f5f8", "#0b0d12")
            case .railBackground: ("#ffffff", "#0f1218")
            case .panel: ("#ffffff", "#161a23")
            case .panelSunken: ("#f8f9fb", "#11141b")
            case .border: ("#e3e7ed", "#262b38")
            case .separator: ("#edf0f4", "#1e2330")
            case .text: ("#0e1116", "#f2f4f8")
            case .secondaryText: ("#5b6372", "#a3a9b8")
            case .tertiaryText: ("#868e9c", "#7d8496")
            case .accent: ("#0d9488", "#2dd4bf")
            case .accentText: ("#0b6b60", "#99f6e4")
            case .accentSoft: ("#e3f8f4", "#153b37")
            case .accentSoftBorder: ("#a7e7dc", "#1f5c55")
            case .primaryButton: ("#14b8a6", "#2dd4bf")
            case .onPrimaryButton: ("#042f2b", "#042f2b")
            case .ringTrack: ("#e5e9f0", "#262b38")
            case .warningBackground: ("#fff7e6", "#2a2110")
            case .warningBorder: ("#f2d49b", "#5c4513")
            case .warningText: ("#5a3d00", "#fde7b0")
            case .warningLink: ("#8a5300", "#fcd34d")
            case .danger: ("#b42318", "#f87171")
            case .switchOff: ("#8c94a2", "#606878")
            }
        }
    }

    /// WCAG 2.x relative luminance of an sRGB colour (0 = black, 1 = white).
    public static func relativeLuminance(_ color: CARGB) -> Double {
        func linear(_ channel: Double) -> Double {
            channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(color.redUnit)
            + 0.7152 * linear(color.greenUnit)
            + 0.0722 * linear(color.blueUnit)
    }

    /// WCAG 2.x contrast ratio between two colours, from 1 (equal) to 21 (black on white).
    /// Argument order does not matter.
    public static func contrastRatio(_ a: CARGB, _ b: CARGB) -> Double {
        let la = relativeLuminance(a)
        let lb = relativeLuminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }
}
