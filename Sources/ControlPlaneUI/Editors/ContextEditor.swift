import SwiftUI
import ControlPlaneKit

/// Sheet for adding or editing a context: name, parent and icon colour token.
public struct ContextEditor: View {
    private let model: ContextOutlineModel
    private let onDone: () -> Void
    @State private var draft: ContextDraft

    public init(model: ContextOutlineModel, draft: ContextDraft, onDone: @escaping () -> Void) {
        self.model = model
        self.onDone = onDone
        _draft = State(initialValue: draft)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CZSpacing.m.value) {
            Text(draft.isNew ? "New context" : "Edit context")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Color.czText)

            CZTextField("Name", text: $draft.name)

            VStack(alignment: .leading, spacing: CZSpacing.xs.value) {
                FieldLabel("Parent")
                Picker("Parent", selection: $draft.parentID) {
                    Text("None (top level)").tag(UUID?.none)
                    ForEach(model.parentOptions(for: draft)) { option in
                        Text(option.title).tag(Optional(option.id))
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            VStack(alignment: .leading, spacing: CZSpacing.xs.value) {
                FieldLabel("Icon colour")
                HStack(spacing: CZSpacing.xs.value) {
                    ForEach(model.colorOptions(for: draft), id: \.self) { token in
                        ColorSwatch(token: token, isSelected: draft.iconColor == token) {
                            draft.iconColor = token
                        }
                    }
                }
            }

            if let error = model.errorMessage {
                CZAlertBanner(title: "Could not save the context", message: error)
            }

            HStack(spacing: CZSpacing.xs.value) {
                Spacer()
                Button("Cancel") {
                    model.errorMessage = nil
                    onDone()
                }
                .buttonStyle(.cz(.secondary, size: .small))
                .keyboardShortcut(.cancelAction)
                Button(draft.isNew ? "Add" : "Save") {
                    if model.save(draft) { onDone() }
                }
                .buttonStyle(.cz(.primary, size: .small))
                .keyboardShortcut(.defaultAction)
                .disabled(!draft.isValid)
            }
        }
        .padding(CZSpacing.l.value)
        .frame(width: 480)
        .background(Color.czSurface)
    }
}

private struct FieldLabel: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Color.czSecondaryText)
    }
}

/// Round colour button; the selected token gets a ring and a check mark.
private struct ColorSwatch: View {
    let token: CZColorToken
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(Color(token))
                .frame(width: 26, height: 26)
                .overlay(Circle().strokeBorder(Color.czCaption, lineWidth: 1))
                .overlay {
                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Color(CZColorToken.white))
                    }
                }
                .padding(3)
                .overlay(
                    Circle().strokeBorder(isSelected ? Color(token) : .clear, lineWidth: 2)
                )
        }
        .buttonStyle(.plain)
        .help(token.rawValue)
        .accessibilityLabel(token.rawValue)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
