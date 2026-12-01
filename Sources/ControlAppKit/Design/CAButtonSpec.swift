import Foundation

/// A fill or text colour expressed in design tokens, so views never use ad-hoc hex values.
public enum CAPaint: Hashable, Sendable {
    /// Solid token colour.
    case token(CAColorToken)
    /// Semantic theme role; resolves per appearance (light / dark).
    case role(CATheme.Role)
    /// Theme role at reduced opacity.
    case roleTinted(CATheme.Role, opacity: Double)
    /// Fully transparent.
    case clear
    /// Use the surrounding foreground colour.
    case inherited
}

/// Button variants from the ControlApp design system.
public enum CAButtonVariant: CaseIterable, Hashable, Sendable {
    case primary, secondary, link
}

/// Button sizes from the ControlApp design system.
public enum CAButtonSize: CaseIterable, Hashable, Sendable {
    case small, normal, large, huge
}

/// Resolved visual metrics for one button variant/size pair.
public struct CAButtonSpec: Hashable, Sendable {
    public let variant: CAButtonVariant
    public let size: CAButtonSize
    /// Delete buttons: the label is drawn in the `danger` role while enabled; the variant decides the rest.
    public let isDestructive: Bool

    public init(variant: CAButtonVariant, size: CAButtonSize, destructive: Bool = false) {
        self.variant = variant
        self.size = size
        isDestructive = destructive
    }

    public var background: CAPaint {
        switch variant {
        case .primary: .role(.primaryButton)
        case .secondary: .role(.panel)
        case .link: .clear
        }
    }

    public var foreground: CAPaint {
        switch variant {
        case .primary: .role(.onPrimaryButton)
        case .secondary: .role(.text)
        case .link: .role(.accentText)
        }
    }

    /// Outline drawn around the button; `.clear` for variants without one.
    public var border: CAPaint {
        switch variant {
        case .secondary: .role(.border)
        case .primary, .link: .clear
        }
    }

    /// Background while hovered; `.clear` for variants that only dim or underline.
    public var hoverBackground: CAPaint {
        switch variant {
        case .secondary: .role(.panelSunken)
        // No theme role for a darker teal keeps on-primary text at 4.5:1, so primary dims instead.
        case .primary, .link: .clear
        }
    }

    /// Opacity while hovered, for variants without a hover colour.
    public var hoverOpacity: Double {
        switch variant {
        case .primary: 0.85
        case .secondary, .link: 1
        }
    }

    public var hoverUnderline: Bool { variant == .link }

    public var disabledBackground: CAPaint {
        variant == .link ? .clear : .role(.panelSunken)
    }

    public var disabledForeground: CAPaint {
        .role(.tertiaryText)
    }

    /// Disabled filled buttons get an outline so the sunken fill stays visible on a panel.
    public var disabledBorder: CAPaint {
        variant == .link ? .clear : .role(.border)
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
        guard isEnabled else { return disabledForeground }
        return isDestructive ? .role(.danger) : foreground
    }

    public func resolvedBorder(isEnabled: Bool) -> CAPaint {
        isEnabled ? border : disabledBorder
    }
}

/// Text input metrics.
public enum CAInputSpec {
    public static let background: CAPaint = .role(.panel)
    public static let border: CAPaint = .role(.border)
    public static let borderWidth: Double = 1
    public static let focusBorder: CAPaint = .role(.accent)
    public static let cornerRadius: Double = CARadius.s.value
    public static let minHeight: Double = 46
    public static let verticalPadding: Double = 12
    public static let horizontalPadding: Double = 28
    public static let fontSize: Double = 15
}

/// Card container metrics.
public enum CACardSpec {
    public static let background: CAPaint = .role(.panel)
    public static let border: CAPaint = .role(.border)
    public static let borderWidth: Double = 2
    public static let cornerRadius: Double = CARadius.m.value
    public static let padding: Double = CASpacing.l.value
    public static let titleSize: Double = 20
    public static let bodySize: Double = 14
}

/// Error / alert banner metrics.
public enum CAAlertSpec {
    public static let background: CAPaint = .roleTinted(.danger, opacity: 0.12)
    public static let icon: CAPaint = .role(.danger)
    public static let cornerRadius: Double = CARadius.s.value
    public static let padding: Double = CASpacing.m.value
    public static let fontSize: Double = 12
}

/// Severity of an alert banner, with its paints.
public enum CAAlertKind: Sendable {
    case error, warning, success

    public var background: CAPaint {
        switch self {
        case .error: CAAlertSpec.background
        case .warning: .role(.warningBackground)
        case .success: .role(.accentSoft)
        }
    }

    public var icon: CAPaint {
        switch self {
        case .error: CAAlertSpec.icon
        case .warning: .role(.warningLink)
        case .success: .role(.accent)
        }
    }

    /// Title colour.
    public var text: CATheme.Role {
        self == .warning ? .warningText : .text
    }

    /// Message colour.
    public var secondaryText: CATheme.Role {
        self == .warning ? .warningText : .secondaryText
    }

    /// SF Symbol drawn before the title.
    public var symbol: String {
        switch self {
        case .error: "xmark.octagon.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .success: "checkmark.circle.fill"
        }
    }
}

/// Corner radii, dash and disabled opacities of the 1.2.0 components that sit off the `CARadius` scale.
public enum CAShapeSpec {
    /// Small controls: the selected segment, the delay field.
    public static let controlRadius: Double = 8
    /// The 32 pt type tile of a card header.
    public static let iconTileRadius: Double = 9
    /// Fields and bars: search field, menu field, segmented filter, rail items and app mark.
    public static let fieldRadius: Double = 10
    /// Panels: editor panels, app tiles, the editor header icon, menu-bar ring tiles.
    public static let panelRadius: Double = 12
    /// Rule and action cards, the context strip's ring cards.
    public static let cardRadius: Double = 14
    /// Dashed outlines: disabled cards, drop targets, the "Add application" tile.
    public static let dash: [CGFloat] = [4, 3]
    /// Disabled menu-bar rows, option cards and remove glyphs.
    public static let disabledOpacity = 0.5
    /// Disabled form controls (menu field, switch track).
    public static let disabledControlOpacity = 0.6
}

/// Layout of the add/edit sheets.
public enum CAEditorSpec {
    /// Sheet width of the rule and action editors.
    public static let width: Double = 560
    /// Height of the scrolling middle part; keeps the title and buttons on a laptop screen.
    public static let maxContentHeight: Double = 640
    /// Between the sections of a sheet.
    public static let sectionSpacing: Double = 18
    /// Between a field caption and its control.
    public static let fieldLabelSpacing: Double = 6
    /// Between side-by-side fields, and between the header icon and title.
    public static let columnSpacing: Double = CASpacing.s.value - 4
    /// Above and below the sheet content.
    public static let contentVerticalPadding: Double = CASpacing.s.value + CASpacing.xxs.value
    /// Inside an editor panel holding controls.
    public static let panelVerticalPadding: Double = CASpacing.s.value - 2
    /// Inside a switch row.
    public static let switchRowVerticalPadding: Double = CASpacing.xs.value + 4
    /// Above the header.
    public static let headerTopPadding: Double = CASpacing.m.value - 2
    /// Between the footer buttons.
    public static let footerSpacing: Double = CASpacing.xs.value + 2
    /// Above and below the footer buttons.
    public static let footerVerticalPadding: Double = CASpacing.s.value - 2
}

/// Checkbox rendered as a selectable option card.
public enum CAOptionCardSpec {
    public static let border: CAPaint = .role(.border)
    public static let borderWidth: Double = 2
    public static let cornerRadius: Double = CARadius.m.value
    public static let padding: Double = CASpacing.m.value
    public static let minHeight: Double = 124
    public static let checkedBackground: CAPaint = .role(.accentSoft)
    public static let checkedBorder: CAPaint = .role(.accentSoftBorder)
    public static let checkedForeground: CAPaint = .role(.text)
    public static let hoverBackground: CAPaint = .role(.panelSunken)
}

/// Compact on/off switch metrics.
public enum CASwitchSpec {
    public static let trackWidth: Double = 34
    public static let trackHeight: Double = 20
    public static let knobInset: Double = 2
    public static let onTrack: CAPaint = .role(.accent)
    public static let offTrack: CAPaint = .role(.switchOff)
    public static let knob: CAPaint = .token(.white)
}

/// Confidence ring geometry per placement, plus the value rules every ring shares.
public struct CARingSpec: Hashable, Sendable {
    public let size: Double
    public let lineWidth: Double

    public init(size: Double, lineWidth: Double) {
        self.size = size
        self.lineWidth = lineWidth
    }

    /// Context strip in the main window.
    public static let mainStrip = CARingSpec(size: 52, lineWidth: 6)
    /// Confidence ring in the rule editor.
    public static let editor = CARingSpec(size: 58, lineWidth: 6)
    /// Context ring in the menu-bar panel.
    public static let menuPanel = CARingSpec(size: 40, lineWidth: 5)
    /// Context row ring in the Contexts pane outline.
    public static let outline = CARingSpec(size: 40, lineWidth: 4)

    /// Unfilled part of every ring and of the rule cards' confidence bar.
    public static let track: CAPaint = .role(.ringTrack)

    /// Confidence clamped to 0...1; NaN counts as 0.
    public static func clamped(_ value: Double) -> Double {
        guard !value.isNaN else { return 0 }
        return min(max(value, 0), 1)
    }

    /// Integer percent drawn inside the ring ("97").
    public static func percentText(_ value: Double) -> String {
        String(Int((clamped(value) * 100).rounded()))
    }
}

/// Scrollbar metrics.
public enum CAScrollbarSpec {
    public static let width: Double = 8
    public static let cornerRadius: Double = CARadius.xs.value
    public static let track: CAPaint = .token(.lightestGray)
    public static let thumb: CAPaint = .token(.lightGray)
}
