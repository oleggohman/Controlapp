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
    @State private var confirmingRemoval = false

    public init(model: RuleEditorModel, draft: RuleDraft, onDone: @escaping () -> Void) {
        self.model = model
        self.onDone = onDone
        _draft = State(initialValue: draft)
    }

    private var info: RuleTypeInfo? { RuleTypeInfo.info(for: draft.type) }
    private var isWiFi: Bool { draft.type == .wifiSSID || draft.type == .wifiBSSID }
    /// The saved rule's row (live match state); nil for a new rule.
    private var savedRow: RuleRow? { draft.id.flatMap { id in model.rows.first { $0.id == id } } }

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

            Rectangle().fill(Color.ca(.separator)).frame(height: 1)
            buttons
                .padding(.horizontal, CASpacing.m.value)
                .padding(.vertical, CASpacing.s.value - 2)
        }
        .frame(width: 560)
        .background(Color.ca(.panelSunken))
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
            Text("The rule is deleted from your configuration.")
        }
    }

    private var removalTitle: String { savedRow?.description ?? info?.title ?? "" }

    /// Type icon tile, type title, "Edit rule" / "New rule" and the live match badge of a saved rule.
    private var header: some View {
        HStack(spacing: CASpacing.s.value - 4) {
            Image(systemName: info?.systemImage ?? RuleTypeInfo.fallbackSystemImage)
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
                Text(draft.isNew ? "New rule" : "Edit rule")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.ca(.secondaryText))
            }
            Spacer(minLength: CASpacing.xs.value)
            if let savedRow {
                StatusBadge(state: savedRow.matchState, text: savedRow.statusBadge)
            }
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
            if let alert = model.sourceAlert(for: draft.type) {
                SourceAlertBanner(alert: alert)
            }

            parameterFields

            suggestionsSection

            HStack(alignment: .top, spacing: CASpacing.s.value - 4) {
                contextPicker
                typePicker
            }

            confidenceRow

            VStack(spacing: 0) {
                switchRow("Negate", caption: "Match when this evidence is absent.", isOn: $draft.negate)
                Rectangle().fill(Color.ca(.separator)).frame(height: 1)
                switchRow("Enabled", caption: "Disabled rules are kept but never evaluated.", isOn: $draft.enabled)
            }
            .editorPanel()

            VStack(alignment: .leading, spacing: CASpacing.xs.value) {
                CATextField("Description (optional)", text: $draft.description)
                if draft.description.isEmpty {
                    Text("Shown as “\(model.summary(type: draft.type, objects: draft.rows))”")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.ca(.secondaryText))
                }
            }

            if let error = model.errorMessage {
                CAAlertBanner(title: "Could not save the rule", message: error)
            }
        }
    }

    // MARK: Sections

    private func switchRow(_ title: String, caption: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            ToggleLabel(title, caption: caption)
        }
        .toggleStyle(.caSwitch)
        .padding(.horizontal, CASpacing.s.value)
        .padding(.vertical, CASpacing.xs.value + 4)
    }

    private var typePicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            FieldLabel("Evidence")
            CAMenuField(
                "Evidence",
                selection: Binding(get: { draft.type }, set: {
                    draft.changeType(to: $0)
                    focusedRow = nil
                }),
                options: RuleTypeInfo.catalog.map { CAMenuOption($0.type, $0.title) }
                    + (info == nil ? [CAMenuOption(draft.type, draft.type.rawValue)] : [])
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
                        .foregroundStyle(Color.ca(.secondaryText))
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
            if info.isApplication {
                applicationTiles(info)
            } else {
                objectRows(info)
            }
        } else {
            Text("This rule type has no editor; its parameters are kept as they are.")
                .font(.system(size: 12))
                .foregroundStyle(Color.ca(.secondaryText))
        }
    }

    /// Application types: a tile per draft row; a blank row is an "Add application" placeholder tile.
    private func applicationTiles(_ info: RuleTypeInfo) -> some View {
        let key = info.fields.first { $0.kind == .application }?.key ?? "bundleID"
        let items = zip(draft.rowIDs, draft.rows).map { id, object in
            let blank = Self.isBlank(object[key])
            return AppTileItem(id: id, title: blank ? nil : model.rowSummary(type: draft.type, object: object),
                               url: blank ? nil : model.applicationURL(of: object))
        }
        // Each message once: a blank row only ever says "Choose an application."
        var issues: [String] = []
        for index in draft.rows.indices {
            for message in model.visibleIssues(row: index, in: draft, showingAll: showAllIssues)
            where !issues.contains(message) {
                issues.append(message)
            }
        }
        if let listIssue = model.visibleIssue(for: RuleValidationIssue.rowsField, row: nil, in: draft,
                                              showingAll: showAllIssues), !issues.contains(listIssue) {
            issues.append(listIssue)
        }
        return VStack(alignment: .leading, spacing: CASpacing.xs.value) {
            FieldLabel(draft.canAddRow ? "Matches any of" : info.title)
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
            ForEach(issues, id: \.self) { IssueText($0) }
            HStack(spacing: CASpacing.xs.value) {
                if draft.canAddRow {
                    Button { openPicker(row: nil) } label: {
                        Label(info.addRowTitle, systemImage: "plus")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.ca(.secondary, size: .small))
                }
                if draft.type == .microphoneInUse, !model.hasAllVideoCallApps(in: draft) {
                    Button { model.addAllVideoCallApps(to: &draft) } label: {
                        Label("All video-call apps", systemImage: "video")
                    }
                    .buttonStyle(.ca(.secondary, size: .small))
                }
            }
        }
    }

    /// Every other type: one editable row per object.
    private func objectRows(_ info: RuleTypeInfo) -> some View {
        ObjectRowsEditor(
            label: draft.canAddRow ? "Matches any of" : info.title,
            rowIDs: draft.rowIDs,
            canAdd: draft.canAddRow,
            canRemove: draft.canRemoveRow,
            addTitle: info.addRowTitle,
            listIssue: model.visibleIssue(for: RuleValidationIssue.rowsField, row: nil, in: draft,
                                          showingAll: showAllIssues),
            onAdd: { draft.addRow() },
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
            }
        )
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
            CAMenuField(field.label, selection: value(field.key, row: row),
                        options: choices.map { CAMenuOption($0.value, $0.title) })
                .frame(width: compact ? 130 : 220)
                .help(field.label)
        case .context:
            CAMenuField(field.label, selection: value(field.key, row: row),
                        options: model.contextOptions.map { CAMenuOption($0.id.uuidString, $0.title) })
                .frame(width: 220)
                .help(field.label)
        case .application:
            // Application rows are shown as tiles (`applicationTiles`), never as a field.
            EmptyView()
        }
    }

    private var contextPicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            FieldLabel("Points to")
            CAMenuField(
                "Points to context",
                selection: $draft.contextID,
                options: model.contextOptions.map { CAMenuOption(Optional($0.id), $0.title) }
            )
            if let message = model.visibleIssue(for: RuleValidationIssue.contextField, row: nil, in: draft,
                                                showingAll: showAllIssues) {
                IssueText(message)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var confidenceRow: some View {
        let tint = draft.contextID.flatMap { model.coordinator.tree.context($0)?.iconColor }
            .map(Color.caTint) ?? Color.ca(.accent)
        return HStack(spacing: CASpacing.s.value) {
            ConfidenceRing(value: draft.confidence, tint: tint, spec: .editor,
                           accessibilityLabel: "Confidence \(CARingSpec.percentText(draft.confidence)) percent")
            VStack(alignment: .leading, spacing: 6) {
                Text("Confidence")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.ca(.text))
                // No `step`: on macOS it draws a tick mark per step. Round to whole percents instead.
                Slider(value: Binding(get: { draft.confidence },
                                      set: { draft.confidence = ($0 * 100).rounded() / 100 }),
                       in: 0...1) {
                    Text("Confidence")
                }
                .labelsHidden()
                .tint(Color.ca(.accent))
            }
        }
        .padding(.horizontal, CASpacing.s.value)
        .padding(.vertical, CASpacing.s.value - 2)
        .editorPanel()
    }

    private var buttons: some View {
        HStack(spacing: CASpacing.xs.value + 2) {
            if !draft.isNew {
                Button("Delete rule") { confirmingRemoval = true }
                    .buttonStyle(.ca(.secondary, size: .small))
                    .foregroundStyle(Color.ca(.danger))
            }
            Spacer()
            Button("Cancel") {
                model.errorMessage = nil
                onDone()
            }
            .buttonStyle(.ca(.secondary, size: .small))
            .keyboardShortcut(.cancelAction)
            Button(draft.isNew ? "Add rule" : "Save rule") {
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
            .font(.system(size: 11, weight: .bold))
            .tracking(0.6)
            .textCase(.uppercase)
            .foregroundStyle(Color.ca(.secondaryText))
    }
}

extension View {
    /// Panel card of the editors: panel fill, 1 pt border, radius 12.
    func editorPanel() -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return background(shape.fill(Color.ca(.panel))).overlay(shape.strokeBorder(Color.ca(.border), lineWidth: 1))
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
            .foregroundStyle(Color.ca(.danger))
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
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.ca(.text))
            Text(caption)
                .font(.system(size: 11))
                .foregroundStyle(Color.ca(.secondaryText))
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
                    .foregroundStyle(Color.ca(.accent))
                Text(suggestion.description)
                    .lineLimit(1)
                    .truncationMode(.middle)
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
