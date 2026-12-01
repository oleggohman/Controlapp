import SwiftUI
import ControlAppKit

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
        VStack(alignment: .leading, spacing: 0) {
            header
            Rectangle().fill(Color.ca(.separator)).frame(height: 1)

            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    FieldLabel("Name")
                    CATextField("Name", text: $draft.name)
                }

                VStack(alignment: .leading, spacing: 6) {
                    FieldLabel("Parent")
                    CAMenuField(
                        "Parent",
                        selection: $draft.parentID,
                        options: [CAMenuOption(UUID?.none, "None (top level)")]
                            + model.parentOptions(for: draft).map { CAMenuOption(Optional($0.id), $0.title) }
                    )
                }

                VStack(alignment: .leading, spacing: 6) {
                    FieldLabel("Icon colour")
                    HStack(spacing: CASpacing.xs.value) {
                        ForEach(model.colorOptions(for: draft), id: \.self) { token in
                            ColorSwatch(token: token, isSelected: draft.iconColor == token) {
                                draft.iconColor = token
                            }
                        }
                    }
                    .padding(.horizontal, CASpacing.s.value)
                    .padding(.vertical, CASpacing.xs.value)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .editorPanel()
                }

                if let error = model.errorMessage {
                    CAAlertBanner(title: "Could not save the context", message: error)
                }
            }
            .padding(.horizontal, CASpacing.m.value)
            .padding(.vertical, CASpacing.s.value + CASpacing.xxs.value)

            Rectangle().fill(Color.ca(.separator)).frame(height: 1)
            EditorFooter(
                deleteTitle: nil,
                saveTitle: draft.isNew ? "Add context" : "Save context",
                saveDisabled: !draft.isValid,
                onCancel: {
                    model.errorMessage = nil
                    onDone()
                },
                onSave: {
                    if model.save(draft) { onDone() }
                }
            )
        }
        .frame(width: 480)
        .background(Color.ca(.panelSunken))
    }

    /// Tinted dot tile, name and "New context" / "Edit context".
    private var header: some View {
        EditorHeader(title: draft.name.isEmpty ? "Untitled context" : draft.name,
                     subtitle: draft.isNew ? "New context" : "Edit context") {
            Circle()
                .fill(Color.caTint(draft.iconColor))
                .frame(width: 18, height: 18)
        }
    }
}

/// Round colour button in the context tint; the selected token gets a ring, a check mark and a focus-visible outline.
private struct ColorSwatch: View {
    let token: CAColorToken
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(Color.caTint(token))
                .frame(width: 26, height: 26)
                .overlay(Circle().strokeBorder(Color.ca(.border), lineWidth: 1))
                .overlay {
                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Color(CAColorToken.white))
                    }
                }
                .padding(3)
                .overlay(
                    Circle().strokeBorder(isSelected ? Color.ca(.accent) : .clear, lineWidth: 2)
                )
        }
        .buttonStyle(.plain)
        .help(token.rawValue)
        .accessibilityLabel(token.rawValue)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
