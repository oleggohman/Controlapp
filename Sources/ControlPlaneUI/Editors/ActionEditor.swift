import SwiftUI
import ControlPlaneKit

/// Sheet for adding or editing an action: type, per-type parameters (with running-app suggestions for
/// bundle IDs), context, when, delay, enabled, description and "Test action".
public struct ActionEditor: View {
    private let model: ActionEditorModel
    private let onDone: () -> Void
    @State private var draft: ActionDraft
    /// Set by a failed save so empty required fields show their messages too.
    @State private var showAllIssues = false
    /// Result of a test run from this sheet; seeded so snapshots can show it.
    @State private var testResult: ActionTestResult?

    public init(model: ActionEditorModel, draft: ActionDraft, testResult: ActionTestResult? = nil,
                onDone: @escaping () -> Void) {
        self.model = model
        self.onDone = onDone
        _draft = State(initialValue: draft)
        _testResult = State(initialValue: testResult)
    }

    private var info: ActionTypeInfo? { ActionTypeInfo.info(for: draft.type) }

    public var body: some View {
        VStack(alignment: .leading, spacing: CZSpacing.m.value) {
            Text(draft.isNew ? "New action" : "Edit action")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Color.czText)

            typePicker

            parameterFields

            contextPicker

            whenPicker

            delayRow

            Toggle(isOn: $draft.enabled) {
                ToggleLabel("Enabled", caption: "Disabled actions are kept but never run.")
            }
            .toggleStyle(.czSwitch)

            CZTextField("Description (optional)", text: $draft.description)
            if draft.description.isEmpty {
                Text("Shown as “\(model.summary(type: draft.type, parameter: draft.parameter))”")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.czCaption)
                    .padding(.top, -CZSpacing.xs.value)
            }

            if let testResult {
                ActionTestBanner(result: testResult)
            }

            if let error = model.errorMessage {
                CZAlertBanner(title: "Could not save the action", message: error)
            }

            buttons
        }
        .padding(CZSpacing.l.value)
        .frame(width: 560)
        .background(Color.czSurface)
        .onChange(of: draft) { testResult = nil }
    }

    // MARK: Sections

    private var typePicker: some View {
        VStack(alignment: .leading, spacing: CZSpacing.xs.value) {
            FieldLabel("Action")
            Picker("Action", selection: Binding(get: { draft.type }, set: { draft.changeType(to: $0) })) {
                ForEach(model.availableTypes) { info in
                    Label(info.title, systemImage: info.systemImage).tag(info.type)
                }
                if !model.availableTypes.contains(where: { $0.type == draft.type }) {
                    Text(info?.title ?? draft.type.rawValue).tag(draft.type)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(maxWidth: .infinity, alignment: .leading)
            if let message = visibleIssue(ActionValidationIssue.typeField) {
                IssueText(message)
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
                        if field.suggestsApplications {
                            applicationSuggestions(for: field.key)
                        }
                    }
                }
            }
        } else {
            Text("This action type has no editor; its parameters are kept as they are.")
                .font(.system(size: 12))
                .foregroundStyle(Color.czSecondaryText)
        }
    }

    @ViewBuilder
    private func fieldEditor(_ field: ActionField) -> some View {
        switch field.kind {
        case .text:
            CZTextField(field.label, text: parameter(field.key))
        case .multiline(let placeholder):
            VStack(alignment: .leading, spacing: CZSpacing.xxs.value) {
                FieldLabel(field.label)
                TextField(field.label, text: parameter(field.key),
                          prompt: Text(placeholder).foregroundStyle(Color.czCaption), axis: .vertical)
                    .labelsHidden()
                    .textFieldStyle(.plain)
                    .lineLimit(3...8)
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(Color.czText)
                    .czInputChrome(focused: false)
            }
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
                .pickerStyle(.segmented)
                .frame(width: 260)
            }
        }
    }

    @ViewBuilder
    private func applicationSuggestions(for key: String) -> some View {
        let suggestions = model.applicationSuggestions
        if !suggestions.isEmpty {
            VStack(alignment: .leading, spacing: CZSpacing.xs.value) {
                FieldLabel("Running applications")
                    .padding(.top, CZSpacing.xxs.value)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: CZSpacing.xs.value)],
                          alignment: .leading, spacing: CZSpacing.xs.value) {
                    ForEach(suggestions.prefix(12)) { app in
                        AppChip(app: app, isSelected: draft.parameter[key] == app.bundleID) {
                            draft.parameter[key] = app.bundleID
                        }
                    }
                }
            }
        }
    }

    private var contextPicker: some View {
        VStack(alignment: .leading, spacing: CZSpacing.xxs.value) {
            HStack(spacing: CZSpacing.s.value) {
                FieldLabel("Context")
                Spacer(minLength: CZSpacing.s.value)
                Picker("Context", selection: $draft.contextID) {
                    if draft.contextID == nil {
                        Text("Choose…").tag(UUID?.none)
                    }
                    ForEach(model.contextOptions) { option in
                        Text(option.title).tag(Optional(option.id))
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 260)
            }
            if let message = visibleIssue(ActionValidationIssue.contextField) {
                IssueText(message)
            }
        }
    }

    private var whenPicker: some View {
        HStack(spacing: CZSpacing.s.value) {
            FieldLabel("When")
            Spacer(minLength: CZSpacing.s.value)
            Picker("When", selection: $draft.when) {
                ForEach(ActionWhen.allCases, id: \.self) { when in
                    Text(ActionEditorModel.whenText(when)).tag(when)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 260)
        }
    }

    private var delayRow: some View {
        VStack(alignment: .leading, spacing: CZSpacing.xxs.value) {
            HStack(spacing: CZSpacing.s.value) {
                FieldLabel("Delay")
                Spacer(minLength: CZSpacing.s.value)
                TextField("Delay", value: $draft.delay, format: .number.precision(.fractionLength(0...1)))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 72)
                Text("seconds")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.czSecondaryText)
                Stepper("Delay", value: $draft.delay, in: 0...ActionEditorModel.maximumDelay, step: 1)
                    .labelsHidden()
            }
            Text(delayCaption)
                .font(.system(size: 11))
                .foregroundStyle(Color.czCaption)
            if let message = model.issue(for: ActionValidationIssue.delayField, in: draft) {
                IssueText(message)
            }
        }
    }

    private var delayCaption: String {
        switch draft.when {
        case .arrival: "Counted from the arrival, after departure actions have finished their delays."
        case .departure: "Counted from leaving the context."
        case .both: "Counted from the start of each phase."
        }
    }

    private var buttons: some View {
        HStack(spacing: CZSpacing.xs.value) {
            Button {
                Task { testResult = await model.test(draft) }
            } label: {
                Label(model.isTesting ? "Testing…" : "Test action", systemImage: "play.fill")
            }
            .buttonStyle(.cz(.secondary, size: .small))
            .disabled(model.isTesting)
            .help("Run this action now with the values above")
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
        if showAllIssues || field == ActionValidationIssue.typeField { return message }
        if field == ActionValidationIssue.contextField { return draft.contextID == nil ? nil : message }
        let value = draft.parameter[field]?.trimmingCharacters(in: .whitespaces) ?? ""
        return value.isEmpty ? nil : message
    }
}

/// A running application; selected when its bundle ID is the field's value.
private struct AppChip: View {
    let app: ActionAppSuggestion
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: CZRadius.xs.value, style: .continuous)
        Button(action: action) {
            HStack(spacing: CZSpacing.xs.value) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "plus.circle")
                    .foregroundStyle(Color(CZColorToken.blue))
                Text(app.name)
                    .lineLimit(1)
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
        .help(app.bundleID)
    }
}
