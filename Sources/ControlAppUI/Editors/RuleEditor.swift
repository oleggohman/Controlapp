import AppKit
import SwiftUI
import UniformTypeIdentifiers
import ControlAppKit

/// Sheet for adding or editing a rule: type, its objects (one row each) with suggestions from the evidence
/// source, target context, confidence, negate, enabled and description.
public struct RuleEditor: View {
    private let model: RuleEditorModel
    private let onDone: () -> Void
    @State private var draft: RuleDraft
    /// Set by a failed save so empty required fields show their messages too.
    @State private var showAllIssues = false
    @State private var isScanning = false
    /// ID of the row whose field was edited or focused last; suggestions fill it when it is empty.
    @State private var focusedRow: UUID?
    /// Open application picker; kept here so its message survives the file panel.
    @State private var picker: ApplicationPickerModel?
    /// ID of the row the open picker fills (when still empty); nil adds a row.
    @State private var pickerRow: UUID?

    public init(model: RuleEditorModel, draft: RuleDraft, onDone: @escaping () -> Void) {
        self.model = model
        self.onDone = onDone
        _draft = State(initialValue: draft)
    }

    private var info: RuleTypeInfo? { RuleTypeInfo.info(for: draft.type) }
    private var isWiFi: Bool { draft.type == .wifiSSID || draft.type == .wifiBSSID }

    /// Height of the scrolling middle part; keeps the title and buttons on a laptop screen.
    private static let maxContentHeight: Double = 660

    public var body: some View {
        VStack(alignment: .leading, spacing: CASpacing.m.value) {
            Text(draft.isNew ? "New rule" : "Edit rule")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Color.caText)
                .padding(.horizontal, CASpacing.l.value)

            ScrollView {
                content
                    .padding(.horizontal, CASpacing.l.value)
            }
            .frame(maxHeight: Self.maxContentHeight)
            .fixedSize(horizontal: false, vertical: true)

            buttons
                .padding(.horizontal, CASpacing.l.value)
        }
        .padding(.vertical, CASpacing.l.value)
        .frame(width: 560)
        .background(Color.caSurface)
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
        }
    }

    // MARK: Sections

    private var typePicker: some View {
        VStack(alignment: .leading, spacing: CASpacing.xs.value) {
            FieldLabel("Evidence")
            Picker("Evidence", selection: Binding(get: { draft.type }, set: {
                draft.changeType(to: $0)
                focusedRow = nil
            })) {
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
                                model.apply(suggestion, to: &draft,
                                            focusedRow: focusedRow.flatMap(draft.index(ofRow:)))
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
            ObjectRowsEditor(
                label: draft.canAddRow ? "Matches any of" : info.title,
                rowIDs: draft.rowIDs,
                canAdd: draft.canAddRow,
                canRemove: draft.canRemoveRow,
                addTitle: info.addRowTitle,
                listIssue: model.visibleIssue(for: RuleValidationIssue.rowsField, row: nil, in: draft,
                                              showingAll: showAllIssues),
                onAdd: {
                    if info.isApplication { openPicker(row: nil) } else { draft.addRow() }
                },
                onRemove: { draft.removeRow(at: $0) },
                issues: { index in model.visibleIssues(row: index, in: draft, showingAll: showAllIssues) },
                rowTitle: { index in
                    guard draft.rows.indices.contains(index),
                          !draft.rows[index].values.allSatisfy(Self.isBlank) else { return nil }
                    return model.rowSummary(type: draft.type, object: draft.rows[index])
                },
                row: { index in
                    if draft.rowIDs.indices.contains(index) {
                        HStack(spacing: CASpacing.xs.value) {
                            ForEach(info.fields) { field in
                                fieldEditor(field, row: draft.rowIDs[index], compact: info.fields.count > 1)
                            }
                        }
                    }
                },
                accessory: {
                    if draft.type == .microphoneInUse, !model.hasAllVideoCallApps(in: draft) {
                        Button {
                            model.addAllVideoCallApps(to: &draft)
                        } label: {
                            Label("Add all video-call apps", systemImage: "video")
                        }
                        .buttonStyle(.ca(.link, size: .small))
                    }
                }
            )
        } else {
            Text("This rule type has no editor; its parameters are kept as they are.")
                .font(.system(size: 12))
                .foregroundStyle(Color.caSecondaryText)
        }
    }

    /// One field of the row with ID `row`; `compact` when the row shows several fields side by side.
    @ViewBuilder
    private func fieldEditor(_ field: RuleField, row: UUID, compact: Bool) -> some View {
        switch field.kind {
        case .text:
            CATextField(field.label, text: value(field.key, row: row)) { focused in
                if focused { focusedRow = row }
            }
        case .choice(let choices):
            Picker(field.label, selection: value(field.key, row: row)) {
                if !choices.contains(where: { $0.value == rowValue(field.key, row: row) }) {
                    Text("Choose…").tag(rowValue(field.key, row: row))
                }
                ForEach(choices, id: \.value) { choice in
                    Text(choice.title).tag(choice.value)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(width: compact ? 130 : 220)
            .help(field.label)
        case .context:
            Picker(field.label, selection: value(field.key, row: row)) {
                if UUID(uuidString: rowValue(field.key, row: row)) == nil {
                    Text("Choose…").tag(rowValue(field.key, row: row))
                }
                ForEach(model.contextOptions) { option in
                    Text(option.title).tag(option.id.uuidString)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(width: 220)
            .help(field.label)
        case .application:
            let object = draft.index(ofRow: row).map { draft.rows[$0] } ?? [:]
            let isBlank = Self.isBlank(object[field.key])
            HStack(spacing: CASpacing.xs.value) {
                ApplicationIcon(url: model.applicationURL(of: object))
                Text(isBlank ? "No application chosen" : model.rowSummary(type: draft.type, object: object))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(isBlank ? Color.caCaption : Color.caText)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: CASpacing.xs.value)
                if isBlank {
                    Button("Choose application…") { openPicker(row: row) }
                        .buttonStyle(.ca(.secondary, size: .small))
                }
            }
            .frame(minHeight: 32)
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
            if let message = model.visibleIssue(for: RuleValidationIssue.contextField, row: nil, in: draft,
                                                showingAll: showAllIssues) {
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

    /// Value of `key` in the row with ID `row`; "" when absent or the row no longer exists.
    private func rowValue(_ key: String, row: UUID) -> String {
        draft.index(ofRow: row).map { draft.rows[$0][key] ?? "" } ?? ""
    }

    /// Binding to one value of the row with ID `row`. A late write after the row was removed (a field editor
    /// committing on focus loss) is dropped instead of landing in the row that took its index.
    private func value(_ key: String, row: UUID) -> Binding<String> {
        Binding(get: { rowValue(key, row: row) }, set: { value in
            if draft.setValue(value, forKey: key, row: row) != nil { focusedRow = row }
        })
    }

    /// Opens the application picker over the current rows; the picked app fills `row` when it is still empty.
    private func openPicker(row: UUID?) {
        if let row { focusedRow = row }
        pickerRow = row
        picker = ApplicationPickerModel(catalog: model.coordinator.applications, existing: draft.rows)
    }

    private static func isBlank(_ text: String?) -> Bool {
        text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true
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

/// Icon of an installed app, or the generic application icon when the app is not found.
struct ApplicationIcon: View {
    let url: URL?
    var size: Double = 24

    var body: some View {
        Image(nsImage: icon)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }

    private var icon: NSImage {
        if let url, FileManager.default.fileExists(atPath: url.path) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSWorkspace.shared.icon(for: .applicationBundle)
    }
}
