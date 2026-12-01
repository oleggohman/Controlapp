import Testing
@testable import ControlAppKit

@Suite("ControlApp component specs")
struct CAButtonSpecTests {
    @Test("Variant maps to background, foreground and hover paint on theme roles", arguments: [
        (CAButtonVariant.primary, CAPaint.role(.primaryButton), CAPaint.role(.onPrimaryButton), CAPaint.clear),
        (.secondary, .role(.panel), .role(.text), .role(.panelSunken)),
        (.link, .clear, .role(.accentText), .clear),
    ])
    func variantPaint(variant: CAButtonVariant, background: CAPaint, foreground: CAPaint, hover: CAPaint) {
        let spec = CAButtonSpec(variant: variant, size: .normal)
        #expect(spec.background == background)
        #expect(spec.foreground == foreground)
        #expect(spec.hoverBackground == hover)
    }

    @Test("Border per variant: only panel-coloured variants when enabled, all but link when disabled", arguments: [
        (CAButtonVariant.primary, CAPaint.clear, CAPaint.role(.border)),
        (.secondary, .role(.border), .role(.border)),
        (.link, .clear, .clear),
    ])
    func border(variant: CAButtonVariant, enabled: CAPaint, disabled: CAPaint) {
        let spec = CAButtonSpec(variant: variant, size: .normal)
        #expect(spec.border == enabled)
        #expect(spec.resolvedBorder(isEnabled: true) == enabled)
        #expect(spec.resolvedBorder(isEnabled: false) == disabled)
    }

    @Test("Variants without a hover colour dim instead; link underlines")
    func hoverFallback() {
        #expect(CAButtonSpec(variant: .primary, size: .normal).hoverOpacity == 0.85)
        #expect(CAButtonSpec(variant: .secondary, size: .normal).hoverOpacity == 1)
        #expect(CAButtonSpec(variant: .link, size: .normal).hoverOpacity == 1)
        #expect(CAButtonSpec(variant: .link, size: .normal).hoverUnderline)
        #expect(!CAButtonSpec(variant: .primary, size: .normal).hoverUnderline)
    }

    @Test("Size maps to min-height and corner radius", arguments: [
        (CAButtonSize.small, 24.0, 16.0),
        (.normal, 38, 40),
        (.large, 50, 48),
        (.huge, 60, 24),
    ])
    func sizeMetrics(size: CAButtonSize, minHeight: Double, radius: Double) {
        let spec = CAButtonSpec(variant: .primary, size: size)
        #expect(spec.minHeight == minHeight)
        #expect(spec.cornerRadius == radius)
        #expect(spec.horizontalPadding > 0)
        #expect(spec.fontSize > 0)
    }

    @Test("Disabled filled variants use the sunken panel and tertiary text", arguments: [
        CAButtonVariant.primary, .secondary,
    ])
    func disabledBackground(variant: CAButtonVariant) {
        let spec = CAButtonSpec(variant: variant, size: .normal)
        #expect(spec.disabledBackground == .role(.panelSunken))
        #expect(spec.disabledForeground == .role(.tertiaryText))
    }

    @Test("Disabled link has no background and tertiary text")
    func disabledLink() {
        let spec = CAButtonSpec(variant: .link, size: .normal)
        #expect(spec.disabledBackground == .clear)
        #expect(spec.disabledForeground == .role(.tertiaryText))
    }

    @Test("Resolved paint depends on enabled and hovered state")
    func resolved() {
        let spec = CAButtonSpec(variant: .primary, size: .normal)
        #expect(spec.resolvedBackground(isEnabled: true, isHovered: false) == .role(.primaryButton))
        // Primary has no hover colour: it keeps its fill and dims.
        #expect(spec.resolvedBackground(isEnabled: true, isHovered: true) == .role(.primaryButton))
        #expect(spec.resolvedBackground(isEnabled: false, isHovered: true) == .role(.panelSunken))
        #expect(spec.resolvedForeground(isEnabled: true) == .role(.onPrimaryButton))
        #expect(spec.resolvedForeground(isEnabled: false) == .role(.tertiaryText))
        let secondary = CAButtonSpec(variant: .secondary, size: .normal)
        #expect(secondary.resolvedBackground(isEnabled: true, isHovered: true) == .role(.panelSunken))
        let link = CAButtonSpec(variant: .link, size: .normal)
        #expect(link.resolvedBackground(isEnabled: true, isHovered: true) == .clear)
    }

    @Test("Destructive buttons draw their label in the danger role while enabled", arguments: CAButtonVariant.allCases)
    func destructiveForeground(variant: CAButtonVariant) {
        let spec = CAButtonSpec(variant: variant, size: .small, destructive: true)
        #expect(spec.resolvedForeground(isEnabled: true) == .role(.danger))
        #expect(spec.resolvedForeground(isEnabled: false) == spec.disabledForeground)
        #expect(CAButtonSpec(variant: variant, size: .small).isDestructive == false)
    }

    @Test("Every confidence ring and bar shares one track colour")
    func ringTrack() {
        #expect(CARingSpec.track == .role(.ringTrack))
    }

    @Test("Component shapes off the radius scale keep their 1.2.0 values")
    func componentShapes() {
        #expect(CAShapeSpec.controlRadius == 8)
        #expect(CAShapeSpec.iconTileRadius == 9)
        #expect(CAShapeSpec.fieldRadius == 10)
        #expect(CAShapeSpec.panelRadius == 12)
        #expect(CAShapeSpec.cardRadius == 14)
        #expect(CAShapeSpec.dash == [4, 3])
        #expect(CAShapeSpec.disabledOpacity == 0.5)
        #expect(CAShapeSpec.disabledControlOpacity == 0.6)
    }

    @Test("Editor sheet spacing keeps its 1.2.0 values")
    func editorSpacing() {
        #expect(CAEditorSpec.sectionSpacing == 18)
        #expect(CAEditorSpec.fieldLabelSpacing == 6)
        #expect(CAEditorSpec.columnSpacing == 12)
        #expect(CAEditorSpec.contentVerticalPadding == 20)
        #expect(CAEditorSpec.panelVerticalPadding == 14)
        #expect(CAEditorSpec.switchRowVerticalPadding == 12)
        #expect(CAEditorSpec.headerTopPadding == 22)
        #expect(CAEditorSpec.footerSpacing == 10)
        #expect(CAEditorSpec.footerVerticalPadding == 14)
        #expect(CAEditorSpec.width == 560)
        #expect(CAEditorSpec.maxContentHeight == 640)
    }

    @Test("Alert kinds take every paint from the spec", arguments: [
        (CAAlertKind.error, CAPaint.roleTinted(.danger, opacity: 0.12), CAPaint.role(.danger),
         CATheme.Role.text, CATheme.Role.secondaryText),
        (.warning, .role(.warningBackground), .role(.warningLink), .warningText, .warningText),
        (.success, .role(.accentSoft), .role(.accent), .text, .secondaryText),
    ])
    func alertKinds(kind: CAAlertKind, background: CAPaint, icon: CAPaint, text: CATheme.Role,
                    secondaryText: CATheme.Role) {
        #expect(kind.background == background)
        #expect(kind.icon == icon)
        #expect(kind.text == text)
        #expect(kind.secondaryText == secondaryText)
    }

    @Test("Input, card, alert, option card and scrollbar metrics")
    func componentMetrics() {
        #expect(CAInputSpec.border == .role(.border))
        #expect(CAInputSpec.borderWidth == 1)
        #expect(CAInputSpec.focusBorder == .role(.accent))
        #expect(CAInputSpec.background == .role(.panel))
        #expect(CAInputSpec.cornerRadius == 16)
        #expect(CAInputSpec.minHeight == 46)
        #expect(CAInputSpec.verticalPadding == 12)
        #expect(CAInputSpec.horizontalPadding == 28)

        #expect(CACardSpec.border == .role(.border))
        #expect(CACardSpec.background == .role(.panel))
        #expect(CACardSpec.borderWidth == 2)
        #expect(CACardSpec.cornerRadius == 20)
        #expect(CACardSpec.padding == 32)

        #expect(CAAlertSpec.background == .roleTinted(.danger, opacity: 0.12))
        #expect(CAAlertSpec.icon == .role(.danger))
        #expect(CAAlertSpec.cornerRadius == 16)
        #expect(CAAlertSpec.padding == 24)
        #expect(CAAlertSpec.fontSize == 12)

        #expect(CAOptionCardSpec.border == .role(.border))
        #expect(CAOptionCardSpec.borderWidth == 2)
        #expect(CAOptionCardSpec.cornerRadius == 20)
        #expect(CAOptionCardSpec.padding == 24)
        #expect(CAOptionCardSpec.minHeight == 124)
        #expect(CAOptionCardSpec.checkedBackground == .role(.accentSoft))
        #expect(CAOptionCardSpec.checkedBorder == .role(.accentSoftBorder))
        #expect(CAOptionCardSpec.checkedForeground == .role(.text))
        #expect(CAOptionCardSpec.hoverBackground == .role(.panelSunken))

        #expect(CAScrollbarSpec.width == 8)
        #expect(CAScrollbarSpec.cornerRadius == 4)
        #expect(CAScrollbarSpec.track == .token(.lightestGray))
        #expect(CAScrollbarSpec.thumb == .token(.lightGray))
    }

    @Test("Switch: 34 x 20 track, accent when on, switch-off grey when off")
    func switchSpec() {
        #expect(CASwitchSpec.trackWidth == 34)
        #expect(CASwitchSpec.trackHeight == 20)
        #expect(CASwitchSpec.knobInset == 2)
        #expect(CASwitchSpec.onTrack == .role(.accent))
        #expect(CASwitchSpec.offTrack == .role(.switchOff))
        #expect(CASwitchSpec.knob == .token(.white))
    }

    @Test("Ring geometry per placement", arguments: [
        (CARingSpec.mainStrip, 52.0, 6.0),
        (.editor, 58, 6),
        (.menuPanel, 40, 5),
        (.outline, 40, 4),
    ])
    func ringGeometry(ring: CARingSpec, size: Double, lineWidth: Double) {
        #expect(ring.size == size)
        #expect(ring.lineWidth == lineWidth)
    }

    @Test("Ring value is clamped to 0...1 and shown as an integer percent", arguments: [
        (0.0, 0.0, "0"),
        (0.974, 0.974, "97"),
        (0.975, 0.975, "98"),
        (1.0, 1.0, "100"),
        (1.7, 1.0, "100"),
        (-0.2, 0.0, "0"),
        (Double.nan, 0.0, "0"),
    ])
    func ringValue(value: Double, clamped: Double, text: String) {
        #expect(CARingSpec.clamped(value) == clamped)
        #expect(CARingSpec.percentText(value) == text)
    }
}
