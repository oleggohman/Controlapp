import SwiftUI
import ControlAppKit

/// ControlApp button: variant colours, size metrics, hover and disabled states from `CAButtonSpec`.
public struct CAButtonStyle: ButtonStyle {
    public let spec: CAButtonSpec
    /// Draws the label in the `danger` role colour (Delete buttons); the variant still decides everything else.
    public let isDestructive: Bool

    public init(_ variant: CAButtonVariant = .primary, size: CAButtonSize = .normal, destructive: Bool = false) {
        spec = CAButtonSpec(variant: variant, size: size)
        isDestructive = destructive
    }

    public func makeBody(configuration: ButtonStyleConfiguration) -> some View {
        CAButtonBody(configuration: configuration, spec: spec, isDestructive: isDestructive)
    }
}

public extension ButtonStyle where Self == CAButtonStyle {
    static func ca(_ variant: CAButtonVariant = .primary, size: CAButtonSize = .normal,
                   destructive: Bool = false) -> CAButtonStyle {
        CAButtonStyle(variant, size: size, destructive: destructive)
    }
}

private struct CAButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let spec: CAButtonSpec
    let isDestructive: Bool

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.caPreviewInteraction) private var previewInteraction
    @State private var isHovered = false

    private var hovered: Bool { isEnabled && (isHovered || previewInteraction) }
    private var isLink: Bool { spec.variant == .link }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: spec.cornerRadius, style: .continuous)
        configuration.label
            .font(.system(size: spec.fontSize, weight: .semibold))
            .underline(hovered && spec.hoverUnderline)
            .caForeground(isDestructive && isEnabled ? .role(.danger) : spec.resolvedForeground(isEnabled: isEnabled))
            .padding(.horizontal, isLink ? 0 : spec.horizontalPadding)
            .frame(minHeight: isLink ? nil : spec.minHeight)
            .background(shape.fill(spec.resolvedBackground(isEnabled: isEnabled, isHovered: hovered).shapeStyle))
            .overlay(shape.strokeBorder(spec.resolvedBorder(isEnabled: isEnabled).shapeStyle, lineWidth: 1))
            .contentShape(shape)
            .opacity(hovered ? spec.hoverOpacity : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .onHover { isHovered = $0 }
            .animation(.ca(.fast), value: hovered)
    }
}
