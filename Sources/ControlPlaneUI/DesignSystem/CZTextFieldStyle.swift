import SwiftUI
import ControlPlaneKit

/// CloudZone input: 1 pt muted-gray border (purple tint when focused), radius 16, min-height 46,
/// padding 12/28; the label floats above the text once focused or filled.
public struct CZTextField: View {
    private let label: String
    @Binding private var text: String

    @FocusState private var isFocused: Bool
    @Environment(\.czPreviewInteraction) private var previewInteraction
    @Environment(\.isEnabled) private var isEnabled

    public init(_ label: String, text: Binding<String>) {
        self.label = label
        _text = text
    }

    private var focused: Bool { isFocused || previewInteraction }
    private var floating: Bool { focused || !text.isEmpty }

    public var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if floating {
                Text(label)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.czSecondaryText)
                    .transition(.opacity)
            }
            TextField(label, text: $text, prompt: floating ? nil : Text(label).foregroundStyle(Color.czCaption))
                .labelsHidden()
                .textFieldStyle(.plain)
                .font(.system(size: CZInputSpec.fontSize))
                .foregroundStyle(isEnabled ? Color.czText : Color(CZColorToken.darkMutedGray))
                .focused($isFocused)
        }
        .czInputChrome(focused: focused)
        .animation(.cz(.fast), value: floating)
    }
}

public extension View {
    /// Applies CloudZone input padding, minimum height and focus-aware border.
    func czInputChrome(focused: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: CZInputSpec.cornerRadius, style: .continuous)
        return self
            .padding(.vertical, CZInputSpec.verticalPadding)
            .padding(.horizontal, CZInputSpec.horizontalPadding)
            .frame(minHeight: CZInputSpec.minHeight, alignment: .leading)
            .background(shape.fill(Color.czSurface))
            .overlay(
                shape.strokeBorder(
                    (focused ? CZInputSpec.focusBorder : CZInputSpec.border).shapeStyle,
                    lineWidth: focused ? CZInputSpec.borderWidth * 2 : CZInputSpec.borderWidth
                )
            )
            .animation(.cz(.fast), value: focused)
    }
}
