import SwiftUI
import ControlPlaneKit

/// CloudZone button: variant colours, size metrics, hover and disabled states from `CZButtonSpec`.
public struct CZButtonStyle: ButtonStyle {
    public let spec: CZButtonSpec

    public init(_ variant: CZButtonVariant = .primary, size: CZButtonSize = .normal) {
        spec = CZButtonSpec(variant: variant, size: size)
    }

    public func makeBody(configuration: ButtonStyleConfiguration) -> some View {
        CZButtonBody(configuration: configuration, spec: spec)
    }
}

public extension ButtonStyle where Self == CZButtonStyle {
    static func cz(_ variant: CZButtonVariant = .primary, size: CZButtonSize = .normal) -> CZButtonStyle {
        CZButtonStyle(variant, size: size)
    }
}

private struct CZButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let spec: CZButtonSpec

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.czPreviewInteraction) private var previewInteraction
    @State private var isHovered = false

    private var hovered: Bool { isEnabled && (isHovered || previewInteraction) }
    private var isLink: Bool { spec.variant == .link }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: spec.cornerRadius, style: .continuous)
        configuration.label
            .font(.system(size: spec.fontSize, weight: .semibold))
            .underline(hovered && spec.hoverUnderline)
            .czForeground(spec.resolvedForeground(isEnabled: isEnabled))
            .padding(.horizontal, isLink ? 0 : spec.horizontalPadding)
            .frame(minHeight: isLink ? nil : spec.minHeight)
            .background(shape.fill(spec.resolvedBackground(isEnabled: isEnabled, isHovered: hovered).shapeStyle))
            .contentShape(shape)
            .opacity(hovered ? spec.hoverOpacity : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .onHover { isHovered = $0 }
            .animation(.cz(.fast), value: hovered)
    }
}
