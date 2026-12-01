import SwiftUI
import ControlAppKit

/// Header of the editor sheets: 40 pt icon tile on accent-soft, bold title, "New …" / "Edit …" subtitle and an
/// optional trailing view (the rule editor's live match badge).
struct EditorHeader<Icon: View, Trailing: View>: View {
    let title: String
    let subtitle: String
    let icon: Icon
    let trailing: Trailing

    init(title: String, subtitle: String, @ViewBuilder icon: () -> Icon, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.subtitle = subtitle
        self.icon = icon()
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: CASpacing.s.value - 4) {
            icon
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.ca(.accentSoft)))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Color.ca(.text))
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.ca(.secondaryText))
            }
            Spacer(minLength: CASpacing.xs.value)
            trailing
        }
        .padding(.horizontal, CASpacing.m.value)
        .padding(.top, CASpacing.m.value - 2)
        .padding(.bottom, CASpacing.s.value)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

extension EditorHeader where Trailing == EmptyView {
    init(title: String, subtitle: String, @ViewBuilder icon: () -> Icon) {
        self.init(title: title, subtitle: subtitle, icon: icon) { EmptyView() }
    }
}

/// Button row of the editor sheets: Delete (saved items only) and optional extra buttons on the left,
/// Cancel (Escape) and the save button (Return) on the right.
struct EditorFooter<Extra: View>: View {
    /// Title of the destructive delete button; nil hides it (new items).
    let deleteTitle: String?
    let saveTitle: String
    let saveDisabled: Bool
    let onDelete: () -> Void
    let onCancel: () -> Void
    let onSave: () -> Void
    let extra: Extra

    init(deleteTitle: String?, saveTitle: String, saveDisabled: Bool = false,
         onDelete: @escaping () -> Void = {}, onCancel: @escaping () -> Void, onSave: @escaping () -> Void,
         @ViewBuilder extra: () -> Extra) {
        self.deleteTitle = deleteTitle
        self.saveTitle = saveTitle
        self.saveDisabled = saveDisabled
        self.onDelete = onDelete
        self.onCancel = onCancel
        self.onSave = onSave
        self.extra = extra()
    }

    var body: some View {
        HStack(spacing: CASpacing.xs.value + 2) {
            if let deleteTitle {
                Button(deleteTitle, action: onDelete)
                    .buttonStyle(.ca(.secondary, size: .small, destructive: true))
            }
            extra
            Spacer()
            Button("Cancel", action: onCancel)
                .buttonStyle(.ca(.secondary, size: .small))
                .keyboardShortcut(.cancelAction)
            Button(saveTitle, action: onSave)
                .buttonStyle(.ca(.primary, size: .small))
                .keyboardShortcut(.defaultAction)
                .disabled(saveDisabled)
        }
        .padding(.horizontal, CASpacing.m.value)
        .padding(.vertical, CASpacing.s.value - 2)
    }
}

extension EditorFooter where Extra == EmptyView {
    init(deleteTitle: String?, saveTitle: String, saveDisabled: Bool = false,
         onDelete: @escaping () -> Void = {}, onCancel: @escaping () -> Void, onSave: @escaping () -> Void) {
        self.init(deleteTitle: deleteTitle, saveTitle: saveTitle, saveDisabled: saveDisabled,
                  onDelete: onDelete, onCancel: onCancel, onSave: onSave) { EmptyView() }
    }
}
