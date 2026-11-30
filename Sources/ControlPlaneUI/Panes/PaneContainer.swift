import SwiftUI
import ControlPlaneKit

/// Common pane layout inside the pale-blue content area: header (title + subtitle) above a scrollable body.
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
                .padding(.horizontal, CZSpacing.xl.value)
                .padding(.top, CZSpacing.xl.value)
                .padding(.bottom, CZSpacing.m.value)
            ScrollView {
                content
                    .padding(.horizontal, CZSpacing.xl.value)
                    .padding(.bottom, CZSpacing.xl.value)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .scrollContentBackground(.hidden)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct PaneHeader: View {
    let pane: MainPane

    var body: some View {
        VStack(alignment: .leading, spacing: CZSpacing.xxs.value) {
            Text(pane.title)
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(Color.czText)
            Text(pane.subtitle)
                .font(.system(size: 14))
                .foregroundStyle(Color.czSecondaryText)
        }
    }
}
