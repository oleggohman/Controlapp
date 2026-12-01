import SwiftUI
import ControlAppKit

/// Checkbox rendered as a ControlApp option card: accent-soft when checked, sunken panel on hover.
public struct CAOptionCardToggleStyle: ToggleStyle {
    public init() {}

    public func makeBody(configuration: ToggleStyleConfiguration) -> some View {
        CAOptionCardBody(configuration: configuration)
    }
}

/// Compact 34 x 20 on/off switch: accent track when on, switch-off grey when off.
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
        return AnyShapeStyle(Color.ca(.panel))
    }

    private var border: AnyShapeStyle {
        if configuration.isOn { return CAOptionCardSpec.checkedBorder.shapeStyle }
        return CAOptionCardSpec.border.shapeStyle
    }

    private var foreground: AnyShapeStyle {
        if configuration.isOn { return CAOptionCardSpec.checkedForeground.shapeStyle }
        return AnyShapeStyle(Color.ca(.text))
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
                    .foregroundStyle(configuration.isOn ? Color.ca(.accent) : Color.ca(.secondaryText))
            }
            .font(.system(size: CACardSpec.bodySize, weight: .medium))
            .foregroundStyle(foreground)
            .padding(CAOptionCardSpec.padding)
            .frame(maxWidth: .infinity, minHeight: CAOptionCardSpec.minHeight, alignment: .topLeading)
            .background(shape.fill(fill))
            .overlay(shape.strokeBorder(border, lineWidth: CAOptionCardSpec.borderWidth))
            .contentShape(shape)
            .opacity(isEnabled ? 1 : CAShapeSpec.disabledOpacity)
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: CASpacing.s.value) {
            // `labelsHidden()` does not remove the label of a custom style; drop it here, otherwise a
            // narrow column squeezes the label text into one character per line and the row grows tall.
            if labelsVisibility != .hidden {
                configuration.label
                    .foregroundStyle(Color.ca(.text))
                Spacer(minLength: 0)
            }
            // A button rather than a tap gesture, so the switch takes keyboard focus and Space toggles it.
            Button {
                configuration.isOn.toggle()
            } label: {
                ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                    Capsule()
                        .fill((configuration.isOn && isEnabled ? CASwitchSpec.onTrack : CASwitchSpec.offTrack).shapeStyle)
                    Circle()
                        .fill(CASwitchSpec.knob.shapeStyle)
                        .padding(CASwitchSpec.knobInset)
                        .shadow(color: .black.opacity(0.15), radius: 1, y: 1)
                }
                .frame(width: CASwitchSpec.trackWidth, height: CASwitchSpec.trackHeight)
                .contentShape(Capsule())
            }
            .buttonStyle(CASwitchTrackButtonStyle())
            .animation(reduceMotion ? nil : .ca(.fast), value: configuration.isOn)
        }
        .opacity(isEnabled ? 1 : CAShapeSpec.disabledControlOpacity)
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
