import Foundation

/// A fill or text colour expressed in design tokens, so views never use ad-hoc hex values.
public enum CZPaint: Hashable, Sendable {
    /// Solid token colour.
    case token(CZColorToken)
    /// Token colour at reduced opacity (e.g. the error banner's red tint).
    case tinted(CZColorToken, opacity: Double)
    /// Fully transparent.
    case clear
    /// Use the surrounding foreground colour.
    case inherited
}

/// Button variants from the CloudZone design system.
public enum CZButtonVariant: CaseIterable, Hashable, Sendable {
    case primary, secondary, inverted, invertedTransparent, transparent, link
}

/// Button sizes from the CloudZone design system.
public enum CZButtonSize: CaseIterable, Hashable, Sendable {
    case small, normal, large, huge
}

/// Resolved visual metrics for one button variant/size pair.
public struct CZButtonSpec: Hashable, Sendable {
    public let variant: CZButtonVariant
    public let size: CZButtonSize

    public init(variant: CZButtonVariant, size: CZButtonSize) {
        self.variant = variant
        self.size = size
    }

    public var background: CZPaint {
        switch variant {
        case .primary: .token(.blue)
        case .secondary: .token(.paleBlue)
        case .inverted: .token(.white)
        case .invertedTransparent, .transparent, .link: .clear
        }
    }

    public var foreground: CZPaint {
        switch variant {
        case .primary, .invertedTransparent: .token(.white)
        case .secondary, .inverted: .token(.darkBlue)
        case .transparent: .inherited
        case .link: .token(.purple)
        }
    }

    /// Background while hovered; `.clear` for variants that only dim or underline.
    public var hoverBackground: CZPaint {
        switch variant {
        case .primary: .token(.purple)
        case .secondary: .token(.lightBlue)
        // "Purple tint" over the white base: lightest-blue is the palette's purple-tinted white.
        case .inverted: .token(.lightestBlue)
        case .invertedTransparent, .transparent, .link: .clear
        }
    }

    /// Opacity while hovered: the design system's 0.75 fallback for variants without a hover colour.
    public var hoverOpacity: Double {
        switch variant {
        case .invertedTransparent, .transparent: 0.75
        case .primary, .secondary, .inverted, .link: 1
        }
    }

    public var hoverUnderline: Bool { variant == .link }

    public var disabledBackground: CZPaint {
        variant == .link ? .clear : .token(.mutedGray)
    }

    public var disabledForeground: CZPaint {
        variant == .link ? .token(.darkMutedGray) : .token(.mediumGray)
    }

    public var minHeight: Double {
        switch size {
        case .small: 24
        case .normal: 38
        case .large: 50
        case .huge: 60
        }
    }

    public var cornerRadius: Double {
        switch size {
        case .small: 16
        case .normal: 40
        case .large: 48
        case .huge: 24
        }
    }

    /// Horizontal content padding, taken from the spacing scale.
    public var horizontalPadding: Double {
        switch size {
        case .small: CZSpacing.s.value
        case .normal: CZSpacing.m.value
        case .large: CZSpacing.l.value
        case .huge: CZSpacing.xl.value
        }
    }

    /// Label point size (system font; the type scale's caption/body-small/body/title).
    public var fontSize: Double {
        switch size {
        case .small: 12
        case .normal: 14
        case .large: 16
        case .huge: 20
        }
    }

    public func resolvedBackground(isEnabled: Bool, isHovered: Bool) -> CZPaint {
        guard isEnabled else { return disabledBackground }
        guard isHovered, hoverBackground != .clear else { return background }
        return hoverBackground
    }

    public func resolvedForeground(isEnabled: Bool) -> CZPaint {
        isEnabled ? foreground : disabledForeground
    }
}

/// Text input metrics.
public enum CZInputSpec {
    public static let border: CZPaint = .token(.mutedGray)
    public static let borderWidth: Double = 1
    /// The skill's indigo focus tint mapped to the nearest palette token.
    public static let focusBorder: CZPaint = .tinted(.purple, opacity: 0.5)
    public static let cornerRadius: Double = CZRadius.s.value
    public static let minHeight: Double = 46
    public static let verticalPadding: Double = 12
    public static let horizontalPadding: Double = 28
    public static let fontSize: Double = 15
}

/// Card container metrics.
public enum CZCardSpec {
    public static let border: CZPaint = .token(.ghostGray)
    public static let borderWidth: Double = 2
    public static let cornerRadius: Double = CZRadius.m.value
    public static let padding: Double = CZSpacing.l.value
    public static let titleSize: Double = 20
    public static let bodySize: Double = 14
}

/// Error / alert banner metrics.
public enum CZAlertSpec {
    public static let background: CZPaint = .tinted(.red, opacity: 0.2)
    public static let icon: CZPaint = .token(.red)
    public static let cornerRadius: Double = CZRadius.s.value
    public static let padding: Double = CZSpacing.m.value
    public static let fontSize: Double = 12
}

/// Checkbox rendered as a selectable option card.
public enum CZOptionCardSpec {
    public static let border: CZPaint = .token(.ghostGray)
    public static let borderWidth: Double = 2
    public static let cornerRadius: Double = CZRadius.m.value
    public static let padding: Double = CZSpacing.m.value
    public static let minHeight: Double = 124
    public static let checkedBackground: CZPaint = .token(.darkBlue)
    public static let checkedForeground: CZPaint = .token(.white)
    public static let hoverBackground: CZPaint = .token(.paleBlue)
}

/// Scrollbar metrics.
public enum CZScrollbarSpec {
    public static let width: Double = 8
    public static let cornerRadius: Double = CZRadius.xs.value
    public static let track: CZPaint = .token(.lightestGray)
    public static let thumb: CZPaint = .token(.lightGray)
}
