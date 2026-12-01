import SwiftUI
import ControlAppKit

/// Edits the object list of a rule (or action): one row per object with its fields, a remove button and the
/// row's validation messages, then an "Add …" button and optional extra buttons.
///
/// The editor owns no data: rows are identified by the draft's stable `rowIDs` (so a row's views and keyboard
/// focus stay with that row when another one is removed) and addressed by index; the caller builds each row's
/// fields and performs add/remove through its draft (e.g. `RuleDraft.addRow()` / `removeRow(at:)`). It does not
/// scroll; the containing sheet scrolls when the list grows.
struct ObjectRowsEditor<RowContent: View, Accessory: View>: View {
    let label: String
    /// One stable ID per row, in row order (`RuleDraft.rowIDs`, `ActionDraft.rowIDs`).
    let rowIDs: [UUID]
    /// Whether the "Add …" button is shown.
    let canAdd: Bool
    /// Whether rows may be removed (false keeps the last row).
    let canRemove: Bool
    let addTitle: String
    /// Problem with the list itself (e.g. no rows), shown above the Add button.
    let listIssue: String?
    let onAdd: () -> Void
    let onRemove: (Int) -> Void
    /// Visible messages of the row at an index.
    let issues: (Int) -> [String]
    /// What the row at an index holds, for its remove button's accessibility label ("Remove Slack"); nil for a
    /// blank row ("Remove entry 2"). Never a bundle ID.
    let rowTitle: (Int) -> String?
    @ViewBuilder let row: (Int) -> RowContent
    @ViewBuilder let accessory: () -> Accessory

    var body: some View {
        VStack(alignment: .leading, spacing: CASpacing.xs.value) {
            FieldLabel(label)
            rowList
            if let listIssue {
                IssueText(listIssue)
            }
            HStack(spacing: CASpacing.s.value) {
                if canAdd {
                    Button(action: onAdd) {
                        Label(addTitle, systemImage: "plus.circle")
                    }
                    .buttonStyle(.ca(.link, size: .small))
                }
                accessory()
                Spacer(minLength: 0)
            }
        }
    }

    private var rowList: some View {
        VStack(alignment: .leading, spacing: CASpacing.xs.value) {
            ForEach(Array(rowIDs.enumerated()), id: \.element) { index, _ in
                VStack(alignment: .leading, spacing: CASpacing.xxs.value) {
                    HStack(alignment: .center, spacing: CASpacing.xs.value) {
                        row(index)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button {
                            onRemove(index)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 15))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(canRemove ? Color.ca(.secondaryText) : Color.ca(.tertiaryText).opacity(CAShapeSpec.disabledOpacity))
                        .disabled(!canRemove)
                        .help("Remove this entry")
                        .accessibilityLabel(rowTitle(index).map { "Remove \($0)" } ?? "Remove entry \(index + 1)")
                    }
                    ForEach(issues(index), id: \.self) { message in
                        IssueText(message)
                    }
                }
            }
        }
    }
}

extension ObjectRowsEditor where Accessory == EmptyView {
    init(
        label: String, rowIDs: [UUID], canAdd: Bool, canRemove: Bool, addTitle: String, listIssue: String?,
        onAdd: @escaping () -> Void, onRemove: @escaping (Int) -> Void, issues: @escaping (Int) -> [String],
        rowTitle: @escaping (Int) -> String?, @ViewBuilder row: @escaping (Int) -> RowContent
    ) {
        self.init(label: label, rowIDs: rowIDs, canAdd: canAdd, canRemove: canRemove, addTitle: addTitle,
                  listIssue: listIssue, onAdd: onAdd, onRemove: onRemove, issues: issues, rowTitle: rowTitle,
                  row: row, accessory: { EmptyView() })
    }
}
