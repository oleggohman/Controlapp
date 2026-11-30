import Testing
@testable import ControlAppKit

@Suite("ControlApp component specs")
struct CAButtonSpecTests {
    @Test("Variant maps to background, foreground and hover paint", arguments: [
        (CAButtonVariant.primary, CAPaint.token(.blue), CAPaint.token(.white), CAPaint.token(.purple)),
        (.secondary, .token(.paleBlue), .token(.darkBlue), .token(.lightBlue)),
        (.inverted, .token(.white), .token(.darkBlue), .token(.lightestBlue)),
        (.invertedTransparent, .clear, .token(.white), .clear),
        (.transparent, .clear, .inherited, .clear),
        (.link, .clear, .token(.purple), .clear),
    ])
    func variantPaint(variant: CAButtonVariant, background: CAPaint, foreground: CAPaint, hover: CAPaint) {
        let spec = CAButtonSpec(variant: variant, size: .normal)
        #expect(spec.background == background)
        #expect(spec.foreground == foreground)
        #expect(spec.hoverBackground == hover)
    }

    @Test("Variants without a hover colour fall back to 0.75 opacity; link underlines")
    func hoverFallback() {
        #expect(CAButtonSpec(variant: .primary, size: .normal).hoverOpacity == 1)
        #expect(CAButtonSpec(variant: .secondary, size: .normal).hoverOpacity == 1)
        #expect(CAButtonSpec(variant: .invertedTransparent, size: .normal).hoverOpacity == 0.75)
        #expect(CAButtonSpec(variant: .transparent, size: .normal).hoverOpacity == 0.75)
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

    @Test("Disabled filled variants use muted-gray background", arguments: [
        CAButtonVariant.primary, .secondary, .inverted, .invertedTransparent, .transparent,
    ])
    func disabledBackground(variant: CAButtonVariant) {
        let spec = CAButtonSpec(variant: variant, size: .normal)
        #expect(spec.disabledBackground == .token(.mutedGray))
        #expect(spec.disabledForeground == .token(.mediumGray))
    }

    @Test("Disabled link has no background and dark-muted-gray text")
    func disabledLink() {
        let spec = CAButtonSpec(variant: .link, size: .normal)
        #expect(spec.disabledBackground == .clear)
        #expect(spec.disabledForeground == .token(.darkMutedGray))
    }

    @Test("Resolved paint depends on enabled and hovered state")
    func resolved() {
        let spec = CAButtonSpec(variant: .primary, size: .normal)
        #expect(spec.resolvedBackground(isEnabled: true, isHovered: false) == .token(.blue))
        #expect(spec.resolvedBackground(isEnabled: true, isHovered: true) == .token(.purple))
        #expect(spec.resolvedBackground(isEnabled: false, isHovered: true) == .token(.mutedGray))
        #expect(spec.resolvedForeground(isEnabled: true) == .token(.white))
        #expect(spec.resolvedForeground(isEnabled: false) == .token(.mediumGray))
        let ghost = CAButtonSpec(variant: .transparent, size: .normal)
        #expect(ghost.resolvedBackground(isEnabled: true, isHovered: true) == .clear)
    }

    @Test("Input, card, alert, option card and scrollbar metrics")
    func componentMetrics() {
        #expect(CAInputSpec.border == .token(.mutedGray))
        #expect(CAInputSpec.borderWidth == 1)
        #expect(CAInputSpec.focusBorder == .tinted(.purple, opacity: 0.5))
        #expect(CAInputSpec.cornerRadius == 16)
        #expect(CAInputSpec.minHeight == 46)
        #expect(CAInputSpec.verticalPadding == 12)
        #expect(CAInputSpec.horizontalPadding == 28)

        #expect(CACardSpec.border == .token(.ghostGray))
        #expect(CACardSpec.borderWidth == 2)
        #expect(CACardSpec.cornerRadius == 20)
        #expect(CACardSpec.padding == 32)

        #expect(CAAlertSpec.background == .tinted(.red, opacity: 0.2))
        #expect(CAAlertSpec.icon == .token(.red))
        #expect(CAAlertSpec.cornerRadius == 16)
        #expect(CAAlertSpec.padding == 24)
        #expect(CAAlertSpec.fontSize == 12)

        #expect(CAOptionCardSpec.border == .token(.ghostGray))
        #expect(CAOptionCardSpec.borderWidth == 2)
        #expect(CAOptionCardSpec.cornerRadius == 20)
        #expect(CAOptionCardSpec.padding == 24)
        #expect(CAOptionCardSpec.minHeight == 124)
        #expect(CAOptionCardSpec.checkedBackground == .token(.darkBlue))
        #expect(CAOptionCardSpec.checkedForeground == .token(.white))
        #expect(CAOptionCardSpec.hoverBackground == .token(.paleBlue))

        #expect(CAScrollbarSpec.width == 8)
        #expect(CAScrollbarSpec.cornerRadius == 4)
        #expect(CAScrollbarSpec.track == .token(.lightestGray))
        #expect(CAScrollbarSpec.thumb == .token(.lightGray))
    }
}
