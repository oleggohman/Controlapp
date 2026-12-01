import SwiftUI
import ControlAppKit

/// One entry of a `CAMenuField`.
public struct CAMenuOption<Value: Hashable>: Identifiable {
    public let value: Value
    public let title: String
    public var id: Value { value }

    public init(_ value: Value, _ title: String) {
        self.value = value
        self.title = title
    }
}

/// Drop-down field on theme roles (panel fill, border, chevron). Shows `placeholder` while the selection is
/// not one of `options`; the menu itself is the system's, so keyboard and VoiceOver behave as usual.
public struct CAMenuField<Value: Hashable>: View {
    private let label: String
    private let placeholder: String
    private let options: [CAMenuOption<Value>]
    @Binding private var selection: Value

    @Environment(\.isEnabled) private var isEnabled

    public init(_ label: String, selection: Binding<Value>, options: [CAMenuOption<Value>], placeholder: String = "Choose…") {
        self.label = label
        self.placeholder = placeholder
        self.options = options
        _selection = selection
    }

    private var selectedTitle: String? {
        options.first { $0.value == selection }?.title
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        Menu {
            Picker(label, selection: $selection) {
                ForEach(options) { option in
                    Text(option.title).tag(option.value)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: CASpacing.xs.value) {
                Text(selectedTitle ?? placeholder)
                    .font(.system(size: 13))
                    .foregroundStyle(selectedTitle == nil ? Color.ca(.tertiaryText) : Color.ca(.text))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.ca(.secondaryText))
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 36)
            .contentShape(shape)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .background(shape.fill(Color.ca(.panel)))
        .overlay(shape.strokeBorder(Color.ca(.border), lineWidth: 1))
        .opacity(isEnabled ? 1 : 0.6)
        .accessibilityLabel(label)
        .accessibilityValue(selectedTitle ?? placeholder)
    }
}
