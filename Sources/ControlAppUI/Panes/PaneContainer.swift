import SwiftUI
import ControlAppKit

/// Common pane layout on the window background: header (title + subtitle + active-context chip) above a
/// scrollable body.
struct PaneContainer<Content: View>: View {
    let pane: MainPane
    let content: Content

    init(_ pane: MainPane, @ViewBuilder content: () -> Content) {
        self.pane = pane
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PaneHeader(pane: pane)
                .padding(.horizontal, CASpacing.xl.value)
                .padding(.top, CASpacing.xl.value)
                .padding(.bottom, CASpacing.m.value)
            ScrollView {
                content
                    .padding(.horizontal, CASpacing.xl.value)
                    .padding(.bottom, CASpacing.xl.value)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .scrollContentBackground(.hidden)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Bold title and subtitle; on the trailing side the active contexts as a status chip (and a warning
/// chip while automatic switching is off). The chips need the `ContextOutlineModel` that `MainWindow`
/// puts in the environment; without it (standalone previews) the header shows title and subtitle only.
struct PaneHeader: View {
    let pane: MainPane

    @Environment(ContextOutlineModel.self) private var outline: ContextOutlineModel?

    var body: some View {
        HStack(alignment: .top, spacing: CASpacing.m.value) {
            VStack(alignment: .leading, spacing: CASpacing.xxs.value) {
                Text(pane.title)
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(Color.ca(.text))
                Text(pane.subtitle)
                    .font(.system(size: 14))
                    .foregroundStyle(Color.ca(.secondaryText))
            }
            Spacer(minLength: 0)
            if let outline {
                statusChips(outline)
                    .padding(.top, CASpacing.xs.value)
            }
        }
    }

    private func statusChips(_ outline: ContextOutlineModel) -> some View {
        let firstActive = outline.rows.first(where: \.isActive)
        return HStack(spacing: CASpacing.xs.value) {
            if !outline.coordinator.settings.enableSwitching {
                Text("Switching is off")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.ca(.warningText))
                    .padding(.horizontal, CASpacing.xs.value)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.ca(.warningBackground)))
                    .overlay(Capsule().strokeBorder(Color.ca(.warningBorder), lineWidth: 1))
            }
            Chip(outline.activeSummary, tint: firstActive.map { Color.caTint($0.iconColor) })
                .accessibilityLabel("Active context: \(outline.activeSummary)")
        }
    }
}
