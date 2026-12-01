import SwiftUI
import ControlAppKit

/// Toolbar of the Rules and Actions panes: count text, search field and the primary "New …" button.
struct PaneSearchToolbar: View {
    let headerText: String
    /// Placeholder and accessibility label of the search field, e.g. "Search rules".
    let searchPrompt: String
    @Binding var query: String
    let newTitle: String
    let canAdd: Bool
    let onNew: () -> Void

    var body: some View {
        HStack(spacing: CASpacing.s.value) {
            Text(headerText)
                .font(.system(size: 12))
                .foregroundStyle(Color.ca(.secondaryText))
            Spacer(minLength: CASpacing.s.value)
            HStack(spacing: CASpacing.xs.value) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.ca(.secondaryText))
                    .accessibilityHidden(true)
                TextField(searchPrompt, text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(Color.ca(.text))
                    .accessibilityLabel(searchPrompt)
            }
            .padding(.horizontal, CASpacing.s.value)
            .frame(width: 220, height: 34)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.ca(.panel)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.ca(.border), lineWidth: 1))
            Button(action: onNew) {
                Label(newTitle, systemImage: "plus")
            }
            .buttonStyle(.ca(.primary, size: .small))
            .disabled(!canAdd)
        }
    }
}

/// Empty list placeholder: the pane's symbol in accent over a centred explanation.
struct PaneEmptyState: View {
    let pane: MainPane
    let text: String

    var body: some View {
        VStack(spacing: CASpacing.s.value) {
            Image(systemName: pane.systemImage)
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(Color.ca(.accent))
            Text(text)
                .foregroundStyle(Color.ca(.secondaryText))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, CASpacing.xl.value)
    }
}

extension View {
    /// "Remove" / "Cancel" confirmation shown while `item` is set; Cancel or dismissal clears it.
    func removalConfirmation<Item>(
        _ title: String,
        item: Binding<Item?>,
        message: @escaping (Item) -> String,
        onRemove: @escaping (Item) -> Void
    ) -> some View {
        confirmationDialog(
            title,
            isPresented: Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } }),
            presenting: item.wrappedValue
        ) { value in
            Button("Remove", role: .destructive) { onRemove(value) }
            Button("Cancel", role: .cancel) {}
        } message: { value in
            Text(message(value))
        }
    }
}
