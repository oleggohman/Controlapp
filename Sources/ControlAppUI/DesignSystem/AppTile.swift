import AppKit
import SwiftUI
import ControlAppKit

/// One application in an editor's tile grid: icon, name and a remove button.
public struct AppTile: View {
    private let title: String
    private let url: URL?
    private let canRemove: Bool
    private let onRemove: () -> Void

    /// `url` locates the app's icon; a missing app shows a dashed question-mark glyph.
    public init(_ title: String, url: URL?, canRemove: Bool, onRemove: @escaping () -> Void) {
        self.title = title
        self.url = url
        self.canRemove = canRemove
        self.onRemove = onRemove
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: AppTileMetrics.cornerRadius, style: .continuous)
        VStack(spacing: CASpacing.xxs.value) {
            if let url, FileManager.default.fileExists(atPath: url.path) {
                ApplicationIcon(url: url, size: 32)
            } else {
                // The system's generic app icon is too pale on the panel; this glyph keeps 4.5:1.
                Image(systemName: "questionmark.app.dashed")
                    .font(.system(size: 26, weight: .regular))
                    .foregroundStyle(Color.ca(.secondaryText))
                    .frame(width: 32, height: 32)
                    .accessibilityHidden(true)
            }
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.ca(.text))
                .multilineTextAlignment(.center)
                .lineLimit(2)
        }
        .padding(CASpacing.xs.value)
        .frame(width: AppTileMetrics.width, height: AppTileMetrics.height)
        .background(shape.fill(Color.ca(.panel)))
        .overlay(shape.strokeBorder(Color.ca(.border), lineWidth: 1))
        .overlay(alignment: .topTrailing) {
            Button(action: onRemove) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(canRemove ? Color.ca(.secondaryText) : Color.ca(.tertiaryText).opacity(0.5))
            }
            .buttonStyle(.plain)
            .disabled(!canRemove)
            .padding(4)
            .help("Remove \(title)")
            .accessibilityLabel("Remove \(title)")
        }
        .accessibilityElement(children: .contain)
    }
}

/// Placeholder tile for a row without an app yet; opens the application picker.
public struct AppAddTile: View {
    private let title = "Add application"
    private let action: () -> Void

    @Environment(\.caPreviewInteraction) private var previewInteraction
    @State private var isHovered = false

    public init(action: @escaping () -> Void) {
        self.action = action
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: AppTileMetrics.cornerRadius, style: .continuous)
        Button(action: action) {
            VStack(spacing: CASpacing.xxs.value) {
                Image(systemName: "plus")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 32, height: 32)
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            .foregroundStyle(Color.ca(.accentText))
            .padding(CASpacing.xs.value)
            .frame(width: AppTileMetrics.width, height: AppTileMetrics.height)
            .background(shape.fill(isHovered || previewInteraction ? Color.ca(.accentSoft) : Color.ca(.panelSunken)))
            .overlay(shape.strokeBorder(Color.ca(.accentSoftBorder), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(title)
    }
}

/// An application row shown by `AppTilesGrid`: `title == nil` is a blank row (placeholder tile).
public struct AppTileItem<ID: Hashable>: Identifiable {
    public let id: ID
    public let title: String?
    public let url: URL?

    public init(id: ID, title: String?, url: URL?) {
        self.id = id
        self.title = title
        self.url = url
    }
}

/// Wrapping grid of app tiles. Blank rows render as "Add application" placeholders that call
/// `onChoose`; filled rows call `onRemove`, which is disabled while `canRemove` is false.
public struct AppTilesGrid<ID: Hashable>: View {
    private let items: [AppTileItem<ID>]
    private let canRemove: Bool
    private let onChoose: (ID) -> Void
    private let onRemove: (ID) -> Void

    public init(
        items: [AppTileItem<ID>],
        canRemove: Bool,
        onChoose: @escaping (ID) -> Void,
        onRemove: @escaping (ID) -> Void
    ) {
        self.items = items
        self.canRemove = canRemove
        self.onChoose = onChoose
        self.onRemove = onRemove
    }

    public var body: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: AppTileMetrics.width), spacing: CASpacing.xs.value, alignment: .leading)],
            alignment: .leading,
            spacing: CASpacing.xs.value
        ) {
            ForEach(items) { item in
                if let title = item.title {
                    AppTile(title, url: item.url, canRemove: canRemove) { onRemove(item.id) }
                } else {
                    AppAddTile { onChoose(item.id) }
                }
            }
        }
    }
}

private enum AppTileMetrics {
    static let width: Double = 88
    static let height: Double = 84
    static let cornerRadius: Double = 12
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
