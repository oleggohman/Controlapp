import Testing
@testable import ControlPlaneKit

@Suite("CloudZone component specs")
struct CZButtonSpecTests {
    @Test("Variant maps to background, foreground and hover paint", arguments: [
        (CZButtonVariant.primary, CZPaint.token(.blue), CZPaint.token(.white), CZPaint.token(.purple)),
        (.secondary, .token(.paleBlue), .token(.darkBlue), .token(.lightBlue)),
        (.inverted, .token(.white), .token(.darkBlue), .token(.lightestBlue)),
        (.invertedTransparent, .clear, .token(.white), .clear),
        (.transparent, .clear, .inherited, .clear),
        (.link, .clear, .token(.purple), .clear),
    ])
    func variantPaint(variant: CZButtonVariant, background: CZPaint, foreground: CZPaint, hover: CZPaint) {
        let spec = CZButtonSpec(variant: variant, size: .normal)
        #expect(spec.background == background)
        #expect(spec.foreground == foreground)
        #expect(spec.hoverBackground == hover)
    }

    @Test("Variants without a hover colour fall back to 0.75 opacity; link underlines")
    func hoverFallback() {
        #expect(CZButtonSpec(variant: .primary, size: .normal).hoverOpacity == 1)
        #expect(CZButtonSpec(variant: .secondary, size: .normal).hoverOpacity == 1)
        #expect(CZButtonSpec(variant: .invertedTransparent, size: .normal).hoverOpacity == 0.75)
        #expect(CZButtonSpec(variant: .transparent, size: .normal).hoverOpacity == 0.75)
        #expect(CZButtonSpec(variant: .link, size: .normal).hoverOpacity == 1)
        #expect(CZButtonSpec(variant: .link, size: .normal).hoverUnderline)
        #expect(!CZButtonSpec(variant: .primary, size: .normal).hoverUnderline)
    }

    @Test("Size maps to min-height and corner radius", arguments: [
        (CZButtonSize.small, 24.0, 16.0),
        (.normal, 38, 40),
        (.large, 50, 48),
        (.huge, 60, 24),
    ])
    func sizeMetrics(size: CZButtonSize, minHeight: Double, radius: Double) {
        let spec = CZButtonSpec(variant: .primary, size: size)
        #expect(spec.minHeight == minHeight)
        #expect(spec.cornerRadius == radius)
        #expect(spec.horizontalPadding > 0)
        #expect(spec.fontSize > 0)
    }

    @Test("Disabled filled variants use muted-gray background", arguments: [
        CZButtonVariant.primary, .secondary, .inverted, .invertedTransparent, .transparent,
    ])
    func disabledBackground(variant: CZButtonVariant) {
        let spec = CZButtonSpec(variant: variant, size: .normal)
        #expect(spec.disabledBackground == .token(.mutedGray))
        #expect(spec.disabledForeground == .token(.mediumGray))
    }

    @Test("Disabled link has no background and dark-muted-gray text")
    func disabledLink() {
        let spec = CZButtonSpec(variant: .link, size: .normal)
        #expect(spec.disabledBackground == .clear)
        #expect(spec.disabledForeground == .token(.darkMutedGray))
    }

    @Test("Resolved paint depends on enabled and hovered state")
    func resolved() {
        let spec = CZButtonSpec(variant: .primary, size: .normal)
        #expect(spec.resolvedBackground(isEnabled: true, isHovered: false) == .token(.blue))
        #expect(spec.resolvedBackground(isEnabled: true, isHovered: true) == .token(.purple))
        #expect(spec.resolvedBackground(isEnabled: false, isHovered: true) == .token(.mutedGray))
        #expect(spec.resolvedForeground(isEnabled: true) == .token(.white))
        #expect(spec.resolvedForeground(isEnabled: false) == .token(.mediumGray))
        let ghost = CZButtonSpec(variant: .transparent, size: .normal)
        #expect(ghost.resolvedBackground(isEnabled: true, isHovered: true) == .clear)
    }

    @Test("Input, card, alert, option card and scrollbar metrics")
    func componentMetrics() {
        #expect(CZInputSpec.border == .token(.mutedGray))
        #expect(CZInputSpec.borderWidth == 1)
        #expect(CZInputSpec.focusBorder == .tinted(.purple, opacity: 0.5))
        #expect(CZInputSpec.cornerRadius == 16)
        #expect(CZInputSpec.minHeight == 46)
        #expect(CZInputSpec.verticalPadding == 12)
        #expect(CZInputSpec.horizontalPadding == 28)

        #expect(CZCardSpec.border == .token(.ghostGray))
        #expect(CZCardSpec.borderWidth == 2)
        #expect(CZCardSpec.cornerRadius == 20)
        #expect(CZCardSpec.padding == 32)

        #expect(CZAlertSpec.background == .tinted(.red, opacity: 0.2))
        #expect(CZAlertSpec.icon == .token(.red))
        #expect(CZAlertSpec.cornerRadius == 16)
        #expect(CZAlertSpec.padding == 24)
        #expect(CZAlertSpec.fontSize == 12)

        #expect(CZOptionCardSpec.border == .token(.ghostGray))
        #expect(CZOptionCardSpec.borderWidth == 2)
        #expect(CZOptionCardSpec.cornerRadius == 20)
        #expect(CZOptionCardSpec.padding == 24)
        #expect(CZOptionCardSpec.minHeight == 124)
        #expect(CZOptionCardSpec.checkedBackground == .token(.darkBlue))
        #expect(CZOptionCardSpec.checkedForeground == .token(.white))
        #expect(CZOptionCardSpec.hoverBackground == .token(.paleBlue))

        #expect(CZScrollbarSpec.width == 8)
        #expect(CZScrollbarSpec.cornerRadius == 4)
        #expect(CZScrollbarSpec.track == .token(.lightestGray))
        #expect(CZScrollbarSpec.thumb == .token(.lightGray))
    }
}
