import SwiftUI
import ControlAppKit

/// Checkbox rendered as a ControlApp option card: dark-blue when checked, pale-blue on hover.
public struct CAOptionCardToggleStyle: ToggleStyle {
    public init() {}

    public func makeBody(configuration: ToggleStyleConfiguration) -> some View {
        CAOptionCardBody(configuration: configuration)
    }
}

/// Compact on/off switch: blue track when on, muted-gray when off.
public struct CASwitchToggleStyle: ToggleStyle {
    public init() {}

    public func makeBody(configuration: ToggleStyleConfiguration) -> some View {
        CASwitchBody(configuration: configuration)
    }
}

public extension ToggleStyle where Self == CAOptionCardToggleStyle {
    static var caOptionCard: CAOptionCardToggleStyle { CAOptionCardToggleStyle() }
}

public extension ToggleStyle where Self == CASwitchToggleStyle {
    static var caSwitch: CASwitchToggleStyle { CASwitchToggleStyle() }
}

private struct CAOptionCardBody: View {
    let configuration: ToggleStyleConfiguration

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.caPreviewInteraction) private var previewInteraction
    @State private var isHovered = false

    private var hovered: Bool { isEnabled && (isHovered || previewInteraction) }

    private var fill: AnyShapeStyle {
        if configuration.isOn { return CAOptionCardSpec.checkedBackground.shapeStyle }
        if hovered { return CAOptionCardSpec.hoverBackground.shapeStyle }
        return AnyShapeStyle(Color.caSurface)
    }

    private var border: AnyShapeStyle {
        if configuration.isOn { return CAOptionCardSpec.checkedBackground.shapeStyle }
        if hovered { return CAOptionCardSpec.hoverBackground.shapeStyle }
        return AnyShapeStyle(Color.caBorder)
    }

    private var foreground: AnyShapeStyle {
        if configuration.isOn { return CAOptionCardSpec.checkedForeground.shapeStyle }
        // Hover fill is pale-blue in both appearances, so keep text dark on it.
        if hovered { return AnyShapeStyle(Color(CAColorToken.darkBlue)) }
        return AnyShapeStyle(Color.caText)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: CAOptionCardSpec.cornerRadius, style: .continuous)
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(alignment: .top, spacing: CASpacing.s.value) {
                configuration.label
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: configuration.isOn ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 18))
                    .foregroundStyle(configuration.isOn ? Color(CAColorToken.blue) : Color.caCaption)
            }
            .font(.system(size: CACardSpec.bodySize, weight: .medium))
            .foregroundStyle(foreground)
            .padding(CAOptionCardSpec.padding)
            .frame(maxWidth: .infinity, minHeight: CAOptionCardSpec.minHeight, alignment: .topLeading)
            .background(shape.fill(fill))
            .overlay(shape.strokeBorder(border, lineWidth: CAOptionCardSpec.borderWidth))
            .contentShape(shape)
            .opacity(isEnabled ? 1 : 0.5)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.ca(.fast), value: hovered)
        .animation(.ca(.fast), value: configuration.isOn)
        .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
    }
}

private struct CASwitchBody: View {
    let configuration: ToggleStyleConfiguration

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.labelsVisibility) private var labelsVisibility

    private let trackWidth: Double = 36
    private let trackHeight: Double = 20
    private let knobInset: Double = 2

    var body: some View {
        HStack(spacing: CASpacing.s.value) {
            // `labelsHidden()` does not remove the label of a custom style; drop it here, otherwise a
            // narrow column squeezes the label text into one character per line and the row grows tall.
            if labelsVisibility != .hidden {
                configuration.label
                    .foregroundStyle(Color.caText)
                Spacer(minLength: 0)
            }
            // A button rather than a tap gesture, so the switch takes keyboard focus and Space toggles it.
            Button {
                configuration.isOn.toggle()
            } label: {
                ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                    Capsule()
                        .fill(Color(configuration.isOn && isEnabled ? .blue : .mutedGray))
                    Circle()
                        .fill(Color(CAColorToken.white))
                        .padding(knobInset)
                        .shadow(color: Color(CAColorToken.black).opacity(0.15), radius: 1, y: 1)
                }
                .frame(width: trackWidth, height: trackHeight)
                .contentShape(Capsule())
            }
            .buttonStyle(CASwitchTrackButtonStyle())
            .animation(.ca(.fast), value: configuration.isOn)
        }
        .opacity(isEnabled ? 1 : 0.6)
        .accessibilityElement(children: .combine)
        // With hidden labels the label view is not in the hierarchy; it still names the switch.
        .accessibilityLabel { combined in
            if labelsVisibility == .hidden {
                configuration.label
            } else {
                combined
            }
        }
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(configuration.isOn ? "On" : "Off")
    }
}

/// Shows the track as it is: the switch draws its own on, off and disabled states.
private struct CASwitchTrackButtonStyle: ButtonStyle {
    func makeBody(configuration: ButtonStyleConfiguration) -> some View {
        configuration.label
    }
}
