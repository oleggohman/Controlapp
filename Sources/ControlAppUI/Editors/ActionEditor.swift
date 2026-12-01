import SwiftUI
import ControlAppKit

/// Sheet for adding or editing an action: type, per-type parameters (open/quit: one row per app, added with the
/// application picker or from the running apps), context, when, delay, enabled, description and "Test action".
public struct ActionEditor: View {
    private let model: ActionEditorModel
    private let onDone: () -> Void
    @State private var draft: ActionDraft
    /// Set by a failed save so empty required fields show their messages too.
    @State private var showAllIssues = false
    /// Result of a test run from this sheet; seeded so snapshots can show it.
    @State private var testResult: ActionTestResult?
    /// Open application picker; kept here so its message survives the file panel.
    @State private var picker: ApplicationPickerModel?
    /// ID of the row the open picker fills (when still empty); nil adds a row.
    @State private var pickerRow: UUID?

    public init(model: ActionEditorModel, draft: ActionDraft, testResult: ActionTestResult? = nil,
                onDone: @escaping () -> Void) {
        self.model = model
        self.onDone = onDone
        _draft = State(initialValue: draft)
        _testResult = State(initialValue: testResult)
    }

    private var info: ActionTypeInfo? { ActionTypeInfo.info(for: draft.type) }

    /// Height of the scrolling middle part; keeps the title and buttons on a laptop screen.
    private static let maxContentHeight: Double = 660

    public var body: some View {
        VStack(alignment: .leading, spacing: CASpacing.m.value) {
            Text(draft.isNew ? "New action" : "Edit action")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Color.caText)
                .padding(.horizontal, CASpacing.l.value)

            ScrollView {
                content
                    .padding(.horizontal, CASpacing.l.value)
            }
            .frame(maxHeight: Self.maxContentHeight)
            .fixedSize(horizontal: false, vertical: true)

            banners
                .padding(.horizontal, CASpacing.l.value)

            buttons
                .padding(.horizontal, CASpacing.l.value)
        }
        .padding(.vertical, CASpacing.l.value)
        .frame(width: 560)
        .background(Color.caSurface)
        .onChange(of: draft) { testResult = nil }
        // `item:` keeps showing the picker while the sheet closes (an `isPresented:` sheet went blank then).
        .sheet(item: $picker) { picker in
            ApplicationPicker(model: picker) { object in
                model.addApplication(object, to: &draft, focusedRow: pickerRow.flatMap(draft.index(ofRow:)))
                self.picker = nil
            } onCancel: {
                self.picker = nil
            }
        }
    }

    /// Everything between the title and the buttons.
    private var content: some View {
        VStack(alignment: .leading, spacing: CASpacing.m.value) {
            typePicker

            parameterFields

            contextPicker

            whenPicker

            delayRow

            Toggle(isOn: $draft.enabled) {
                ToggleLabel("Enabled", caption: "Disabled actions are kept but never run.")
            }
            .toggleStyle(.caSwitch)

            CATextField("Description (optional)", text: $draft.description)
            if draft.description.isEmpty {
                Text("Shown as “\(model.summary(type: draft.type, objects: draft.rows))”")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.caCaption)
                    .padding(.top, -CASpacing.xs.value)
            }
        }
    }

    /// Test result and save error, kept below the scrolling part so they show next to the buttons.
    @ViewBuilder
    private var banners: some View {
        if let testResult {
            ActionTestBanner(result: testResult)
        }
        if let error = model.errorMessage {
            CAAlertBanner(title: "Could not save the action", message: error)
        }
    }

    // MARK: Sections

    private var typePicker: some View {
        VStack(alignment: .leading, spacing: CASpacing.xs.value) {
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
        if let info, info.isApplication {
            VStack(alignment: .leading, spacing: CASpacing.s.value) {
                ObjectRowsEditor(
                    label: info.fields.first?.label ?? info.title,
                    rowIDs: draft.rowIDs,
                    canAdd: draft.canAddRow,
                    canRemove: draft.canRemoveRow,
                    addTitle: info.addRowTitle,
                    listIssue: visibleIssue(ActionValidationIssue.rowsField),
                    onAdd: { openPicker(row: nil) },
                    onRemove: { draft.removeRow(at: $0) },
                    issues: { _ in [] },
                    rowTitle: { index in
                        guard draft.rows.indices.contains(index), !ActionEditorModel.isBlank(draft.rows[index]) else {
                            return nil
                        }
                        return model.displayName(of: draft.rows[index])
                    },
                    row: applicationRow
                )
                applicationSuggestions
            }
        } else if let info {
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
            Text("This action type has no editor; its parameters are kept as they are.")
                .font(.system(size: 12))
                .foregroundStyle(Color.caSecondaryText)
        }
    }

    @ViewBuilder
    private func fieldEditor(_ field: ActionField) -> some View {
        switch field.kind {
        case .text:
            CATextField(field.label, text: parameter(field.key))
        case .multiline(let placeholder):
            VStack(alignment: .leading, spacing: CASpacing.xxs.value) {
                FieldLabel(field.label)
                TextField(field.label, text: parameter(field.key),
                          prompt: Text(placeholder).foregroundStyle(Color.caCaption), axis: .vertical)
                    .labelsHidden()
                    .textFieldStyle(.plain)
                    .lineLimit(3...8)
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(Color.caText)
                    .caInputChrome(focused: false)
            }
        case .choice(let choices):
            HStack(spacing: CASpacing.s.value) {
                FieldLabel(field.label)
                Spacer(minLength: CASpacing.s.value)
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
        case .application:
            EmptyView() // Edited as rows, see `parameterFields`.
        }
    }

    /// One app row: icon + name, or the "Choose application…" button while the row is blank.
    private func applicationRow(_ index: Int) -> some View {
        let object = draft.rows.indices.contains(index) ? draft.rows[index] : [:]
        let isBlank = ActionEditorModel.isBlank(object)
        return HStack(spacing: CASpacing.xs.value) {
            ApplicationIcon(url: model.applicationURL(of: object))
            Text(isBlank ? "No application chosen" : model.displayName(of: object))
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isBlank ? Color.caCaption : Color.caText)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: CASpacing.xs.value)
            if isBlank {
                Button("Choose application…") { openPicker(row: index) }
                    .buttonStyle(.ca(.secondary, size: .small))
            }
        }
        .frame(minHeight: 32)
    }

    /// Running apps; picking one adds it as a row (an app already in the list is shown as selected).
    @ViewBuilder
    private var applicationSuggestions: some View {
        let suggestions = model.applicationSuggestions
        if !suggestions.isEmpty {
            VStack(alignment: .leading, spacing: CASpacing.xs.value) {
                FieldLabel("Running applications")
                    .padding(.top, CASpacing.xxs.value)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: CASpacing.xs.value)],
                          alignment: .leading, spacing: CASpacing.xs.value) {
                    ForEach(suggestions.prefix(12)) { app in
                        AppChip(app: app, isSelected: model.contains(["bundleID": app.bundleID], in: draft)) {
                            model.addApplication(["bundleID": app.bundleID, "name": app.name], to: &draft,
                                                 focusedRow: nil)
                        }
                    }
                }
            }
        }
    }

    private var contextPicker: some View {
        VStack(alignment: .leading, spacing: CASpacing.xxs.value) {
            HStack(spacing: CASpacing.s.value) {
                FieldLabel("Context")
                Spacer(minLength: CASpacing.s.value)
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
        HStack(spacing: CASpacing.s.value) {
            FieldLabel("When")
            Spacer(minLength: CASpacing.s.value)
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
        VStack(alignment: .leading, spacing: CASpacing.xxs.value) {
            HStack(spacing: CASpacing.s.value) {
                FieldLabel("Delay")
                Spacer(minLength: CASpacing.s.value)
                TextField("Delay", value: $draft.delay, format: .number.precision(.fractionLength(0...1)))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 72)
                Text("seconds")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.caSecondaryText)
                Stepper("Delay", value: $draft.delay, in: 0...ActionEditorModel.maximumDelay, step: 1)
                    .labelsHidden()
            }
            Text(delayCaption)
                .font(.system(size: 11))
                .foregroundStyle(Color.caCaption)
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
        HStack(spacing: CASpacing.xs.value) {
            Button {
                Task { testResult = await model.test(draft) }
            } label: {
                Label(model.isTesting ? "Testing…" : "Test action", systemImage: "play.fill")
            }
            .buttonStyle(.ca(.secondary, size: .small))
            .disabled(model.isTesting)
            .help("Run this action now with the values above")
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

    /// Opens the application picker over the current rows; the picked app fills `row` when it is still empty.
    private func openPicker(row: Int?) {
        pickerRow = row.flatMap { draft.rowIDs.indices.contains($0) ? draft.rowIDs[$0] : nil }
        picker = ApplicationPickerModel(catalog: model.coordinator.applications, existing: draft.rows)
    }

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

/// A running application; selected when it is already one of the rows.
private struct AppChip: View {
    let app: ActionAppSuggestion
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: CARadius.xs.value, style: .continuous)
        Button(action: action) {
            HStack(spacing: CASpacing.xs.value) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "plus.circle")
                    .foregroundStyle(Color(CAColorToken.blue))
                Text(app.name)
                    .lineLimit(1)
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
        .help(isSelected ? "\(app.name) is in the list" : "Add \(app.name)")
    }
}
