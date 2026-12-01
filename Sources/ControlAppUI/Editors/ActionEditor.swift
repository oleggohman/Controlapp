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
    @State private var confirmingRemoval = false

    public init(model: ActionEditorModel, draft: ActionDraft, testResult: ActionTestResult? = nil,
                onDone: @escaping () -> Void) {
        self.model = model
        self.onDone = onDone
        _draft = State(initialValue: draft)
        _testResult = State(initialValue: testResult)
    }

    private var info: ActionTypeInfo? { ActionTypeInfo.info(for: draft.type) }

    /// Height of the scrolling middle part; keeps the title and buttons on a laptop screen.
    private static let maxContentHeight: Double = 640

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Rectangle().fill(Color.ca(.separator)).frame(height: 1)

            ScrollView {
                content
                    .padding(.horizontal, CASpacing.m.value)
                    .padding(.vertical, CASpacing.s.value + CASpacing.xxs.value)
            }
            .frame(maxHeight: Self.maxContentHeight)
            .fixedSize(horizontal: false, vertical: true)

            banners
                .padding(.horizontal, CASpacing.m.value)
                .padding(.bottom, CASpacing.xs.value)

            Rectangle().fill(Color.ca(.separator)).frame(height: 1)
            buttons
                .padding(.horizontal, CASpacing.m.value)
                .padding(.vertical, CASpacing.s.value - 2)
        }
        .frame(width: 560)
        .background(Color.ca(.panelSunken))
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
        .confirmationDialog("Remove “\(removalTitle)”?", isPresented: $confirmingRemoval, titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                if let id = draft.id { model.remove(id) }
                onDone()
            }
        } message: {
            Text("The action is deleted from your configuration.")
        }
    }

    private var removalTitle: String {
        draft.id.flatMap { id in model.rows.first { $0.id == id }?.title } ?? info?.title ?? ""
    }

    /// Type icon tile, type title and "Edit action" / "New action".
    private var header: some View {
        HStack(spacing: CASpacing.s.value - 4) {
            Image(systemName: info?.systemImage ?? "bolt")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.ca(.accentText))
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.ca(.accentSoft)))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(info?.title ?? draft.type.rawValue)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Color.ca(.text))
                    .lineLimit(1)
                Text(draft.isNew ? "New action" : "Edit action")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.ca(.secondaryText))
            }
            Spacer(minLength: CASpacing.xs.value)
        }
        .padding(.horizontal, CASpacing.m.value)
        .padding(.top, CASpacing.m.value - 2)
        .padding(.bottom, CASpacing.s.value)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// Everything between the header and the buttons.
    private var content: some View {
        VStack(alignment: .leading, spacing: 18) {
            parameterFields

            HStack(alignment: .top, spacing: CASpacing.s.value - 4) {
                contextPicker
                typePicker
            }

            VStack(alignment: .leading, spacing: CASpacing.s.value) {
                whenPicker
                delayRow
            }
            .padding(.horizontal, CASpacing.s.value)
            .padding(.vertical, CASpacing.s.value - 2)
            .editorPanel()

            Toggle(isOn: $draft.enabled) {
                ToggleLabel("Enabled", caption: "Disabled actions are kept but never run.")
            }
            .toggleStyle(.caSwitch)
            .padding(.horizontal, CASpacing.s.value)
            .padding(.vertical, CASpacing.xs.value + 4)
            .editorPanel()

            VStack(alignment: .leading, spacing: CASpacing.xs.value) {
                CATextField("Description (optional)", text: $draft.description)
                if draft.description.isEmpty {
                    Text("Shown as “\(model.summary(type: draft.type, objects: draft.rows))”")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.ca(.secondaryText))
                }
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
        VStack(alignment: .leading, spacing: 6) {
            FieldLabel("Action")
            CAMenuField(
                "Action",
                selection: Binding(get: { draft.type }, set: { draft.changeType(to: $0) }),
                options: model.availableTypes.map { CAMenuOption($0.type, $0.title) }
                    + (model.availableTypes.contains { $0.type == draft.type }
                       ? [] : [CAMenuOption(draft.type, info?.title ?? draft.type.rawValue)])
            )
            if let message = visibleIssue(ActionValidationIssue.typeField) {
                IssueText(message)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var parameterFields: some View {
        if let info, info.isApplication {
            VStack(alignment: .leading, spacing: CASpacing.s.value) {
                applicationTiles(info)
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
                .foregroundStyle(Color.ca(.secondaryText))
        }
    }

    /// Open/quit: a tile per draft row; a blank row is an "Add application" placeholder tile.
    private func applicationTiles(_ info: ActionTypeInfo) -> some View {
        let items = zip(draft.rowIDs, draft.rows).map { id, object in
            let blank = ActionEditorModel.isBlank(object)
            return AppTileItem(id: id, title: blank ? nil : model.displayName(of: object),
                               url: blank ? nil : model.applicationURL(of: object))
        }
        return VStack(alignment: .leading, spacing: CASpacing.xs.value) {
            FieldLabel(info.fields.first?.label ?? info.title)
            if !items.isEmpty {
                AppTilesGrid(
                    items: items,
                    canRemove: draft.canRemoveRow,
                    onChoose: { openPicker(row: $0) },
                    onRemove: { id in
                        if let index = draft.index(ofRow: id) { draft.removeRow(at: index) }
                    }
                )
            }
            if let message = visibleIssue(ActionValidationIssue.rowsField) {
                IssueText(message)
            }
            if draft.canAddRow {
                Button { openPicker(row: nil) } label: {
                    Label(info.addRowTitle, systemImage: "plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.ca(.secondary, size: .small))
            }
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
                          prompt: Text(placeholder).foregroundStyle(Color.ca(.tertiaryText)), axis: .vertical)
                    .labelsHidden()
                    .textFieldStyle(.plain)
                    .lineLimit(3...8)
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(Color.ca(.text))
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
            EmptyView() // Edited as tiles, see `parameterFields`.
        }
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
        VStack(alignment: .leading, spacing: 6) {
            FieldLabel("Context")
            CAMenuField(
                "Context",
                selection: $draft.contextID,
                options: model.contextOptions.map { CAMenuOption(Optional($0.id), $0.title) }
            )
            if let message = visibleIssue(ActionValidationIssue.contextField) {
                IssueText(message)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(.trailing)
                    .font(.system(size: 13))
                    .foregroundStyle(Color.ca(.text))
                    .padding(.horizontal, CASpacing.xs.value)
                    .frame(width: 72, height: 28)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.ca(.panelSunken)))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.ca(.border), lineWidth: 1))
                Text("seconds")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.ca(.secondaryText))
                Stepper("Delay", value: $draft.delay, in: 0...ActionEditorModel.maximumDelay, step: 1)
                    .labelsHidden()
            }
            Text(delayCaption)
                .font(.system(size: 11))
                .foregroundStyle(Color.ca(.secondaryText))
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
        HStack(spacing: CASpacing.xs.value + 2) {
            if !draft.isNew {
                Button("Delete action") { confirmingRemoval = true }
                    .buttonStyle(.ca(.secondary, size: .small, destructive: true))
            }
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
            Button(draft.isNew ? "Add action" : "Save action") {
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
    private func openPicker(row: UUID?) {
        pickerRow = row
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
                    .foregroundStyle(Color.ca(.accent))
                Text(app.name)
                    .lineLimit(1)
                    .foregroundStyle(Color.ca(.text))
                Spacer(minLength: 0)
            }
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, CASpacing.s.value)
            .padding(.vertical, CASpacing.xs.value)
            .background(shape.fill(isSelected ? Color.ca(.accentSoft) : Color.ca(.panel)))
            .overlay(shape.strokeBorder(isSelected ? Color.ca(.accentSoftBorder) : Color.ca(.border), lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .help(isSelected ? "\(app.name) is in the list" : "Add \(app.name)")
    }
}
