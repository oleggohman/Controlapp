import Foundation

/// 8-bit sRGB triple with convenience unit (0...1) accessors.
public struct CARGB: Hashable, Sendable {
    public let red: UInt8
    public let green: UInt8
    public let blue: UInt8

    public init(red: UInt8, green: UInt8, blue: UInt8) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// Parses `#rrggbb` or `rrggbb` (any case). Anything else (3 or 8 digits, non-hex characters) yields black.
    public init(hex: String) {
        let digits = hex.hasPrefix("#") ? hex.dropFirst() : Substring(hex)
        let value = digits.count == 6 && digits.allSatisfy(\.isHexDigit) ? UInt32(digits, radix: 16) ?? 0 : 0
        self.init(
            red: UInt8((value >> 16) & 0xff),
            green: UInt8((value >> 8) & 0xff),
            blue: UInt8(value & 0xff)
        )
    }

    public var redUnit: Double { Double(red) / 255 }
    public var greenUnit: Double { Double(green) / 255 }
    public var blueUnit: Double { Double(blue) / 255 }
}

/// ControlApp color palette. Raw values are stable kebab-case names used for persistence.
public enum CAColorToken: String, CaseIterable, Codable, Hashable, Sendable {
    case blue = "blue"
    case purple = "purple"
    case pink = "pink"
    case darkBlue = "dark-blue"
    case mutedBlue = "muted-blue"
    case white = "white"
    case black = "black"
    case ghostGray = "ghost-gray"
    case lightestGray = "lightest-gray"
    case mutedGray = "muted-gray"
    case lightGray = "light-gray"
    case mediumGray = "medium-gray"
    case darkMutedGray = "dark-muted-gray"
    case paleBlue = "pale-blue"
    case lightestBlue = "lightest-blue"
    case lightBlue = "light-blue"
    case mediumBlue = "medium-blue"
    case red = "red"
    case orange = "orange"

    /// Lowercase `#rrggbb` hex string.
    public var hex: String {
        switch self {
        case .blue: "#2fa8f7"
        case .purple: "#5d77f9"
        case .pink: "#af85f5"
        case .darkBlue: "#0e1e4d"
        case .mutedBlue: "#323f68"
        case .white: "#ffffff"
        case .black: "#000000"
        case .ghostGray: "#e4e5eb"
        case .lightestGray: "#ededed"
        case .mutedGray: "#ced0d9"
        case .lightGray: "#aaaebd"
        case .mediumGray: "#666a80"
        case .darkMutedGray: "#909090"
        case .paleBlue: "#eef2fb"
        case .lightestBlue: "#dfe4fe"
        case .lightBlue: "#c5d3f4"
        case .mediumBlue: "#9fb2e8"
        case .red: "#f96c5d"
        case .orange: "#f8a23a"
        }
    }

    /// RGB components parsed from `hex`.
    public var rgb: CARGB { CARGB(hex: hex) }

    /// Colour a context with this token is drawn in (rings, dots, labels) for the given appearance.
    /// Readable palette colours are kept; tokens below 3:1 on `panel` or `accentSoft` are shifted
    /// in lightness (same hue) until they reach it, e.g. white becomes grey on a light panel.
    public func contextTint(for appearance: CATheme.Appearance) -> CARGB {
        let pair = contextTintHexPair
        return CARGB(hex: appearance == .light ? pair.light : pair.dark)
    }

    private var contextTintHexPair: (light: String, dark: String) {
        switch self {
        case .blue: ("#098ade", "#2fa8f7")
        case .purple: ("#5d77f9", "#627bf9")
        case .pink: ("#9c69f3", "#af85f5")
        case .darkBlue: ("#0e1e4d", "#5f80e2")
        case .mutedBlue: ("#323f68", "#7183bb")
        case .white: ("#858585", "#ffffff")
        case .black: ("#000000", "#858585")
        case .ghostGray: ("#7f84a0", "#e4e5eb")
        case .lightestGray: ("#848484", "#ededed")
        case .mutedGray: ("#7f849c", "#ced0d9")
        case .lightGray: ("#7f859c", "#aaaebd")
        case .mediumGray: ("#666a80", "#808499")
        case .darkMutedGray: ("#858585", "#909090")
        case .paleBlue: ("#5d83d9", "#eef2fb")
        case .lightestBlue: ("#617afa", "#dfe4fe")
        case .lightBlue: ("#5a82e0", "#c5d3f4")
        case .mediumBlue: ("#6382da", "#9fb2e8")
        case .red: ("#f73f2c", "#f96c5d")
        case .orange: ("#c77007", "#f8a23a")
        }
    }
}

/// Spacing scale in points.
public enum CASpacing: CaseIterable, Sendable {
    case xxs, xs, s, m, l, xl, xxl, xxxl, huge, giant

    public var value: Double {
        switch self {
        case .xxs: 4
        case .xs: 8
        case .s: 16
        case .m: 24
        case .l: 32
        case .xl: 40
        case .xxl: 48
        case .xxxl: 64
        case .huge: 80
        case .giant: 96
        }
    }
}

/// Corner radii in points.
public enum CARadius: CaseIterable, Sendable {
    case xs, s, m, l, xl

    public var value: Double {
        switch self {
        case .xs: 4
        case .s: 16
        case .m: 20
        case .l: 32
        case .xl: 40
        }
    }
}

/// Animation durations in seconds; all use ease-in-out.
public enum CADuration: CaseIterable, Sendable {
    case fastest, fast, normal, slow, slowest

    public var seconds: Double {
        switch self {
        case .fastest: 0.1
        case .fast: 0.15
        case .normal: 0.25
        case .slow: 0.35
        case .slowest: 0.5
        }
    }
}
