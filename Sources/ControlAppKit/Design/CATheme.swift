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
            case .windowBackground: ("#F3F5F8", "#0B0D12")
            case .railBackground: ("#FFFFFF", "#0F1218")
            case .panel: ("#FFFFFF", "#161A23")
            case .panelSunken: ("#F8F9FB", "#11141B")
            case .border: ("#E3E7ED", "#262B38")
            case .separator: ("#EDF0F4", "#1E2330")
            case .text: ("#0E1116", "#F2F4F8")
            case .secondaryText: ("#5B6372", "#A3A9B8")
            case .tertiaryText: ("#868E9C", "#7D8496")
            case .accent: ("#0D9488", "#2DD4BF")
            case .accentText: ("#0B6B60", "#99F6E4")
            case .accentSoft: ("#E3F8F4", "#153B37")
            case .accentSoftBorder: ("#A7E7DC", "#1F5C55")
            case .primaryButton: ("#14B8A6", "#2DD4BF")
            case .onPrimaryButton: ("#042F2B", "#042F2B")
            case .ringTrack: ("#E5E9F0", "#262B38")
            case .warningBackground: ("#FFF7E6", "#2A2110")
            case .warningBorder: ("#F2D49B", "#5C4513")
            case .warningText: ("#5A3D00", "#FDE7B0")
            case .warningLink: ("#8A5300", "#FCD34D")
            case .danger: ("#B42318", "#F87171")
            case .switchOff: ("#8C94A2", "#606878")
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
