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
        VStack(alignment: .leading, spacing: CASpacing.m.value) {
            Text(draft.isNew ? "New rule" : "Edit rule")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Color.caText)

            typePicker

            if let alert = model.sourceAlert(for: draft.type) {
                SourceAlertBanner(alert: alert)
            }

            suggestionsSection

            parameterFields

            contextPicker

            confidenceRow

            VStack(alignment: .leading, spacing: CASpacing.s.value) {
                Toggle(isOn: $draft.negate) {
                    ToggleLabel("Negate", caption: "Match when this evidence is absent.")
                }
                Toggle(isOn: $draft.enabled) {
                    ToggleLabel("Enabled", caption: "Disabled rules are kept but never evaluated.")
                }
            }
            .toggleStyle(.caSwitch)

            CATextField("Description (optional)", text: $draft.description)
            if draft.description.isEmpty {
                Text("Shown as “\(model.summary(type: draft.type, objects: draft.rows))”")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.caCaption)
                    .padding(.top, -CASpacing.xs.value)
            }

            if let error = model.errorMessage {
                CAAlertBanner(title: "Could not save the rule", message: error)
            }

            buttons
        }
        .padding(CASpacing.l.value)
        .frame(width: 560)
        .background(Color.caSurface)
    }

    // MARK: Sections

    private var typePicker: some View {
        VStack(alignment: .leading, spacing: CASpacing.xs.value) {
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
            VStack(alignment: .leading, spacing: CASpacing.xs.value) {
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
                        .buttonStyle(.ca(.link, size: .small))
                        .disabled(isScanning || model.sourceAlert(for: draft.type) != nil)
                    }
                }
                if suggestions.isEmpty {
                    Text("Nothing seen yet.")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.caCaption)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: CASpacing.xs.value)],
                              alignment: .leading, spacing: CASpacing.xs.value) {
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

    // TODO(task 7b): edit every row (add/remove, per-row suggestions); this interim editor shows the first row.
    @ViewBuilder
    private var parameterFields: some View {
        if let info {
            VStack(alignment: .leading, spacing: CASpacing.s.value) {
                ForEach(info.fields) { field in
                    VStack(alignment: .leading, spacing: CASpacing.xxs.value) {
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
                .foregroundStyle(Color.caSecondaryText)
        }
    }

    @ViewBuilder
    private func fieldEditor(_ field: RuleField) -> some View {
        switch field.kind {
        case .text:
            CATextField(field.label, text: parameter(field.key))
        case .choice(let choices):
            HStack(spacing: CASpacing.s.value) {
                FieldLabel(field.label)
                Spacer(minLength: CASpacing.s.value)
                Picker(field.label, selection: parameter(field.key)) {
                    if !choices.contains(where: { $0.value == firstRow[field.key] }) {
                        Text("Choose…").tag(firstRow[field.key] ?? "")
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
            HStack(spacing: CASpacing.s.value) {
                FieldLabel(field.label)
                Spacer(minLength: CASpacing.s.value)
                Picker(field.label, selection: parameter(field.key)) {
                    if UUID(uuidString: firstRow[field.key] ?? "") == nil {
                        Text("Choose…").tag(firstRow[field.key] ?? "")
                    }
                    ForEach(model.contextOptions) { option in
                        Text(option.title).tag(option.id.uuidString)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 220)
            }
        case .application:
            // TODO(task 7c): ApplicationPicker. Until then the app is shown by name only.
            HStack(spacing: CASpacing.s.value) {
                FieldLabel(field.label)
                Spacer(minLength: CASpacing.s.value)
                Text(Self.isBlank(firstRow[field.key]) ? "None" : model.rowSummary(type: draft.type, object: firstRow))
                    .font(.system(size: 13))
                    .foregroundStyle(Color.caText)
            }
        }
    }

    private var contextPicker: some View {
        VStack(alignment: .leading, spacing: CASpacing.xxs.value) {
            HStack(spacing: CASpacing.s.value) {
                FieldLabel("Points to context")
                Spacer(minLength: CASpacing.s.value)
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
        VStack(alignment: .leading, spacing: CASpacing.xs.value) {
            HStack {
                FieldLabel("Confidence")
                Spacer()
                Text(draft.confidence, format: .percent.precision(.fractionLength(0)))
                    .font(.system(size: 14, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Color(CAColorToken.blue))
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
            .foregroundStyle(Color.caSecondaryText)
            .tint(Color(CAColorToken.blue))
        }
    }

    private var buttons: some View {
        HStack(spacing: CASpacing.xs.value) {
            Spacer()
            Button("Cancel") {
                model.errorMessage = nil
                onDone()
            }
            .buttonStyle(.ca(.secondary, size: .small))
            .keyboardShortcut(.cancelAction)
            Button(draft.isNew ? "Add" : "Save") {
                if model.save(draft) {
                    onDone()
                } else {
                    showAllIssues = true
                }
            }
            .buttonStyle(.ca(.primary, size: .small))
            .keyboardShortcut(.defaultAction)
        }
    }

    // MARK: Helpers

    /// The first row (empty when the draft has none).
    private var firstRow: [String: String] { draft.rows.first ?? [:] }

    /// Binding to one value of the first row; an absent key reads as "".
    private func parameter(_ key: String) -> Binding<String> {
        Binding(get: { firstRow[key] ?? "" }, set: { value in
            if draft.rows.isEmpty { draft.rows = [[:]] }
            draft.rows[0][key] = value
        })
    }

    private static func isBlank(_ text: String?) -> Bool {
        text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true
    }

    /// Issues are shown once the field has a value, or for every field after a failed save.
    private func visibleIssue(_ field: String) -> String? {
        let isDraftLevel = field == RuleValidationIssue.contextField
        guard let message = isDraftLevel ? model.issue(for: field, in: draft) : model.issue(for: field, row: 0, in: draft)
        else { return nil }
        if showAllIssues { return message }
        if isDraftLevel { return draft.contextID == nil ? nil : message }
        let value = firstRow[field]?.trimmingCharacters(in: .whitespaces) ?? ""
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
            .foregroundStyle(Color.caSecondaryText)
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
            .foregroundStyle(Color.caDangerText)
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
                .foregroundStyle(Color.caText)
            Text(caption)
                .font(.system(size: 11))
                .foregroundStyle(Color.caSecondaryText)
        }
    }
}

/// A suggested rule; selected when the draft already reflects it (`RuleEditorModel.isSelected`).
private struct SuggestionChip: View {
    let suggestion: RuleSuggestion
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: CARadius.xs.value, style: .continuous)
        Button(action: action) {
            HStack(spacing: CASpacing.xs.value) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "plus.circle")
                    .foregroundStyle(Color(CAColorToken.blue))
                Text(suggestion.description)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(Color.caText)
                Spacer(minLength: 0)
            }
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, CASpacing.s.value)
            .padding(.vertical, CASpacing.xs.value)
            .background(shape.fill(isSelected ? Color.caSelection : Color.caSurface))
            .overlay(shape.strokeBorder(isSelected ? Color(CAColorToken.blue) : Color.caBorder, lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .help(suggestion.description)
    }
}
