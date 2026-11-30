import SwiftUI
import ControlAppKit

/// Sheet for adding or editing a rule: type, per-type parameters with suggestions from the evidence
/// source, target context, confidence, negate, enabled and description.
public struct RuleEditor: View {
    private let model: RuleEditorModel
    private let onDone: () -> Void
    @State private var draft: RuleDraft
    /// Set by a failed save so empty required fields show their messages too.
    @State private var showAllIssues = false
    @State private var isScanning = false

    public init(model: RuleEditorModel, draft: RuleDraft, onDone: @escaping () -> Void) {
        self.model = model
        self.onDone = onDone
        _draft = State(initialValue: draft)
    }

    private var info: RuleTypeInfo? { RuleTypeInfo.info(for: draft.type) }
    private var isWiFi: Bool { draft.type == .wifiSSID || draft.type == .wifiBSSID }

    public var body: some View {
        VStack(alignment: .leading, spacing: CZSpacing.m.value) {
            Text(draft.isNew ? "New rule" : "Edit rule")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Color.czText)

            typePicker

            if let alert = model.sourceAlert(for: draft.type) {
                SourceAlertBanner(alert: alert)
            }

            suggestionsSection

            parameterFields

            contextPicker

            confidenceRow

            VStack(alignment: .leading, spacing: CZSpacing.s.value) {
                Toggle(isOn: $draft.negate) {
                    ToggleLabel("Negate", caption: "Match when this evidence is absent.")
                }
                Toggle(isOn: $draft.enabled) {
                    ToggleLabel("Enabled", caption: "Disabled rules are kept but never evaluated.")
                }
            }
            .toggleStyle(.czSwitch)

            CZTextField("Description (optional)", text: $draft.description)
            if draft.description.isEmpty {
                Text("Shown as “\(model.summary(type: draft.type, parameter: draft.parameter))”")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.czCaption)
                    .padding(.top, -CZSpacing.xs.value)
            }

            if let error = model.errorMessage {
                CZAlertBanner(title: "Could not save the rule", message: error)
            }

            buttons
        }
        .padding(CZSpacing.l.value)
        .frame(width: 560)
        .background(Color.czSurface)
    }

    // MARK: Sections

    private var typePicker: some View {
        VStack(alignment: .leading, spacing: CZSpacing.xs.value) {
            FieldLabel("Evidence")
            Picker("Evidence", selection: Binding(get: { draft.type }, set: { draft.changeType(to: $0) })) {
                ForEach(RuleTypeInfo.catalog) { info in
                    Text(info.title).tag(info.type)
                }
                if info == nil {
                    Text(draft.type.rawValue).tag(draft.type)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var suggestionsSection: some View {
        let suggestions = model.suggestions(for: draft.type)
        if !suggestions.isEmpty || isWiFi {
            VStack(alignment: .leading, spacing: CZSpacing.xs.value) {
                HStack {
                    FieldLabel("Suggestions")
                    Spacer()
                    if isWiFi {
                        Button {
                            Task {
                                isScanning = true
                                await model.scanNearbyNetworks()
                                isScanning = false
                            }
                        } label: {
                            Label(isScanning ? "Scanning…" : "Scan for networks",
                                  systemImage: "antenna.radiowaves.left.and.right")
                        }
                        .buttonStyle(.cz(.link, size: .small))
                        .disabled(isScanning || model.sourceAlert(for: draft.type) != nil)
                    }
                }
                if suggestions.isEmpty {
                    Text("Nothing seen yet.")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.czCaption)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: CZSpacing.xs.value)],
                              alignment: .leading, spacing: CZSpacing.xs.value) {
                        ForEach(suggestions.prefix(12), id: \.self) { suggestion in
                            SuggestionChip(
                                suggestion: suggestion,
                                isSelected: model.isSelected(suggestion, in: draft)
                            ) {
                                model.apply(suggestion, to: &draft)
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var parameterFields: some View {
        if let info {
            VStack(alignment: .leading, spacing: CZSpacing.s.value) {
                ForEach(info.fields) { field in
                    VStack(alignment: .leading, spacing: CZSpacing.xxs.value) {
                        fieldEditor(field)
                        if let message = visibleIssue(field.key) {
                            IssueText(message)
                        }
                    }
                }
            }
        } else {
            Text("This rule type has no editor; its parameters are kept as they are.")
                .font(.system(size: 12))
                .foregroundStyle(Color.czSecondaryText)
        }
    }

    @ViewBuilder
    private func fieldEditor(_ field: RuleField) -> some View {
        switch field.kind {
        case .text:
            CZTextField(field.label, text: parameter(field.key))
        case .choice(let choices):
            HStack(spacing: CZSpacing.s.value) {
                FieldLabel(field.label)
                Spacer(minLength: CZSpacing.s.value)
                Picker(field.label, selection: parameter(field.key)) {
                    if !choices.contains(where: { $0.value == draft.parameter[field.key] }) {
                        Text("Choose…").tag(draft.parameter[field.key] ?? "")
                    }
                    ForEach(choices, id: \.value) { choice in
                        Text(choice.title).tag(choice.value)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 220)
            }
        case .context:
            HStack(spacing: CZSpacing.s.value) {
                FieldLabel(field.label)
                Spacer(minLength: CZSpacing.s.value)
                Picker(field.label, selection: parameter(field.key)) {
                    if UUID(uuidString: draft.parameter[field.key] ?? "") == nil {
                        Text("Choose…").tag(draft.parameter[field.key] ?? "")
                    }
                    ForEach(model.contextOptions) { option in
                        Text(option.title).tag(option.id.uuidString)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 220)
            }
        }
    }

    private var contextPicker: some View {
        VStack(alignment: .leading, spacing: CZSpacing.xxs.value) {
            HStack(spacing: CZSpacing.s.value) {
                FieldLabel("Points to context")
                Spacer(minLength: CZSpacing.s.value)
                Picker("Points to context", selection: $draft.contextID) {
                    if draft.contextID == nil {
                        Text("Choose…").tag(UUID?.none)
                    }
                    ForEach(model.contextOptions) { option in
                        Text(option.title).tag(Optional(option.id))
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 220)
            }
            if let message = visibleIssue(RuleValidationIssue.contextField) {
                IssueText(message)
            }
        }
    }

    private var confidenceRow: some View {
        VStack(alignment: .leading, spacing: CZSpacing.xs.value) {
            HStack {
                FieldLabel("Confidence")
                Spacer()
                Text(draft.confidence, format: .percent.precision(.fractionLength(0)))
                    .font(.system(size: 14, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Color(CZColorToken.blue))
            }
            // No `step`: on macOS it draws a tick mark per step. Round to whole percents instead.
            Slider(value: Binding(get: { draft.confidence },
                                  set: { draft.confidence = ($0 * 100).rounded() / 100 }),
                   in: 0...1) {
                Text("Confidence")
            } minimumValueLabel: {
                Text("0%")
            } maximumValueLabel: {
                Text("100%")
            }
            .labelsHidden()
            .font(.system(size: 11))
            .foregroundStyle(Color.czSecondaryText)
            .tint(Color(CZColorToken.blue))
        }
    }

    private var buttons: some View {
        HStack(spacing: CZSpacing.xs.value) {
            Spacer()
            Button("Cancel") {
                model.errorMessage = nil
                onDone()
            }
            .buttonStyle(.cz(.secondary, size: .small))
            .keyboardShortcut(.cancelAction)
            Button(draft.isNew ? "Add" : "Save") {
                if model.save(draft) {
                    onDone()
                } else {
                    showAllIssues = true
                }
            }
            .buttonStyle(.cz(.primary, size: .small))
            .keyboardShortcut(.defaultAction)
        }
    }

    // MARK: Helpers

    /// Binding to one parameter; an absent key reads as "".
    private func parameter(_ key: String) -> Binding<String> {
        Binding(get: { draft.parameter[key] ?? "" }, set: { draft.parameter[key] = $0 })
    }

    /// Issues are shown once the field has a value, or for every field after a failed save.
    private func visibleIssue(_ field: String) -> String? {
        guard let message = model.issue(for: field, in: draft) else { return nil }
        if showAllIssues { return message }
        if field == RuleValidationIssue.contextField { return draft.contextID == nil ? nil : message }
        let value = draft.parameter[field]?.trimmingCharacters(in: .whitespaces) ?? ""
        return value.isEmpty ? nil : message
    }
}

struct FieldLabel: View {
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

struct IssueText: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Label(text, systemImage: "exclamationmark.circle.fill")
            .font(.system(size: 11))
            .foregroundStyle(Color.czDangerText)
    }
}

struct ToggleLabel: View {
    let title: String
    let caption: String

    init(_ title: String, caption: String) {
        self.title = title
        self.caption = caption
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color.czText)
            Text(caption)
                .font(.system(size: 11))
                .foregroundStyle(Color.czSecondaryText)
        }
    }
}

/// A suggested rule; selected when the draft already reflects it (`RuleEditorModel.isSelected`).
private struct SuggestionChip: View {
    let suggestion: RuleSuggestion
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: CZRadius.xs.value, style: .continuous)
        Button(action: action) {
            HStack(spacing: CZSpacing.xs.value) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "plus.circle")
                    .foregroundStyle(Color(CZColorToken.blue))
                Text(suggestion.description)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(Color.czText)
                Spacer(minLength: 0)
            }
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, CZSpacing.s.value)
            .padding(.vertical, CZSpacing.xs.value)
            .background(shape.fill(isSelected ? Color.czSelection : Color.czSurface))
            .overlay(shape.strokeBorder(isSelected ? Color(CZColorToken.blue) : Color.czBorder, lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .help(suggestion.description)
    }
}
