import Foundation

/// A fill or text colour expressed in design tokens, so views never use ad-hoc hex values.
public enum CAPaint: Hashable, Sendable {
    /// Solid token colour.
    case token(CAColorToken)
    /// Token colour at reduced opacity (e.g. the error banner's red tint).
    case tinted(CAColorToken, opacity: Double)
    /// Fully transparent.
    case clear
    /// Use the surrounding foreground colour.
    case inherited
}

/// Button variants from the ControlApp design system.
public enum CAButtonVariant: CaseIterable, Hashable, Sendable {
    case primary, secondary, inverted, invertedTransparent, transparent, link
}

/// Button sizes from the ControlApp design system.
public enum CAButtonSize: CaseIterable, Hashable, Sendable {
    case small, normal, large, huge
}

/// Resolved visual metrics for one button variant/size pair.
public struct CAButtonSpec: Hashable, Sendable {
    public let variant: CAButtonVariant
    public let size: CAButtonSize

    public init(variant: CAButtonVariant, size: CAButtonSize) {
        self.variant = variant
        self.size = size
    }

    public var background: CAPaint {
        switch variant {
        case .primary: .token(.blue)
        case .secondary: .token(.paleBlue)
        case .inverted: .token(.white)
        case .invertedTransparent, .transparent, .link: .clear
        }
    }

    public var foreground: CAPaint {
        switch variant {
        case .primary, .invertedTransparent: .token(.white)
        case .secondary, .inverted: .token(.darkBlue)
        case .transparent: .inherited
        case .link: .token(.purple)
        }
    }

    /// Background while hovered; `.clear` for variants that only dim or underline.
    public var hoverBackground: CAPaint {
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

    public var disabledBackground: CAPaint {
        variant == .link ? .clear : .token(.mutedGray)
    }

    public var disabledForeground: CAPaint {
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
        case .small: CASpacing.s.value
        case .normal: CASpacing.m.value
        case .large: CASpacing.l.value
        case .huge: CASpacing.xl.value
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

    public func resolvedBackground(isEnabled: Bool, isHovered: Bool) -> CAPaint {
        guard isEnabled else { return disabledBackground }
        guard isHovered, hoverBackground != .clear else { return background }
        return hoverBackground
    }

    public func resolvedForeground(isEnabled: Bool) -> CAPaint {
        isEnabled ? foreground : disabledForeground
    }
}

/// Text input metrics.
public enum CAInputSpec {
    public static let border: CAPaint = .token(.mutedGray)
    public static let borderWidth: Double = 1
    /// The skill's indigo focus tint mapped to the nearest palette token.
    public static let focusBorder: CAPaint = .tinted(.purple, opacity: 0.5)
    public static let cornerRadius: Double = CARadius.s.value
    public static let minHeight: Double = 46
    public static let verticalPadding: Double = 12
    public static let horizontalPadding: Double = 28
    public static let fontSize: Double = 15
}

/// Card container metrics.
public enum CACardSpec {
    public static let border: CAPaint = .token(.ghostGray)
    public static let borderWidth: Double = 2
    public static let cornerRadius: Double = CARadius.m.value
    public static let padding: Double = CASpacing.l.value
    public static let titleSize: Double = 20
    public static let bodySize: Double = 14
}

/// Error / alert banner metrics.
public enum CAAlertSpec {
    public static let background: CAPaint = .tinted(.red, opacity: 0.2)
    public static let icon: CAPaint = .token(.red)
    public static let cornerRadius: Double = CARadius.s.value
    public static let padding: Double = CASpacing.m.value
    public static let fontSize: Double = 12
}

/// Checkbox rendered as a selectable option card.
public enum CAOptionCardSpec {
    public static let border: CAPaint = .token(.ghostGray)
    public static let borderWidth: Double = 2
    public static let cornerRadius: Double = CARadius.m.value
    public static let padding: Double = CASpacing.m.value
    public static let minHeight: Double = 124
    public static let checkedBackground: CAPaint = .token(.darkBlue)
    public static let checkedForeground: CAPaint = .token(.white)
    public static let hoverBackground: CAPaint = .token(.paleBlue)
}

/// Scrollbar metrics.
public enum CAScrollbarSpec {
    public static let width: Double = 8
    public static let cornerRadius: Double = CARadius.xs.value
    public static let track: CAPaint = .token(.lightestGray)
    public static let thumb: CAPaint = .token(.lightGray)
}
