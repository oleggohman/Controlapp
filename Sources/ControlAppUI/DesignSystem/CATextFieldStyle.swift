import SwiftUI
import ControlAppKit

/// ControlApp input: 1 pt border (2 pt accent when focused), radius 16, min-height 46,
/// padding 12/28; the label floats above the text once focused or filled.
public struct CATextField: View {
    private let label: String
    @Binding private var text: String
    private let onFocusChange: ((Bool) -> Void)?

    @FocusState private var isFocused: Bool
    @Environment(\.caPreviewInteraction) private var previewInteraction
    @Environment(\.isEnabled) private var isEnabled

    /// `onFocusChange` is called when the field gains (true) or loses (false) keyboard focus.
    public init(_ label: String, text: Binding<String>, onFocusChange: ((Bool) -> Void)? = nil) {
        self.label = label
        _text = text
        self.onFocusChange = onFocusChange
    }

    private var focused: Bool { isFocused || previewInteraction }
    private var floating: Bool { focused || !text.isEmpty }

    public var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if floating {
                Text(label)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.ca(.secondaryText))
                    .transition(.opacity)
            }
            TextField(label, text: $text, prompt: floating ? nil : Text(label).foregroundStyle(Color.ca(.tertiaryText)))
                .labelsHidden()
                .textFieldStyle(.plain)
                .font(.system(size: CAInputSpec.fontSize))
                .foregroundStyle(isEnabled ? Color.ca(.text) : Color.ca(.tertiaryText))
                .focused($isFocused)
                .onChange(of: isFocused) { _, focused in onFocusChange?(focused) }
        }
        .caInputChrome(focused: focused)
        .animation(.ca(.fast), value: floating)
    }
}

public extension View {
    /// Applies ControlApp input padding, minimum height and focus-aware border.
    func caInputChrome(focused: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: CAInputSpec.cornerRadius, style: .continuous)
        return self
            .padding(.vertical, CAInputSpec.verticalPadding)
            .padding(.horizontal, CAInputSpec.horizontalPadding)
            .frame(minHeight: CAInputSpec.minHeight, alignment: .leading)
            .background(shape.fill(CAInputSpec.background.shapeStyle))
            .overlay(
                shape.strokeBorder(
                    (focused ? CAInputSpec.focusBorder : CAInputSpec.border).shapeStyle,
                    lineWidth: focused ? CAInputSpec.borderWidth * 2 : CAInputSpec.borderWidth
                )
            )
            .animation(.ca(.fast), value: focused)
    }
}
