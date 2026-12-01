import AppKit
import SwiftUI
import UniformTypeIdentifiers
import ControlAppKit

/// "Add application" sheet: a name search over the installed applications (icon + name + folder, never a bundle
/// ID) with ↑/↓/Return navigation, plus "Choose…" to pick any `.app` in a file panel.
///
/// Reusable by every app list (rules, actions): the caller owns `model` (with the rows it already has) and
/// inserts the object `{bundleID, name}` passed to `onPick`.
public struct ApplicationPicker: View {
    private let model: ApplicationPickerModel
    private let onPick: ([String: String]) -> Void
    private let onCancel: () -> Void
    @FocusState private var searchFocused: Bool
    /// Row the arrow keys asked to scroll into view (serial makes repeated requests distinct).
    @State private var scrollRequest: ScrollRequest?
    @Environment(\.caPreviewInteraction) private var previewInteraction

    public init(model: ApplicationPickerModel, onPick: @escaping ([String: String]) -> Void,
                onCancel: @escaping () -> Void) {
        self.model = model
        self.onPick = onPick
        self.onCancel = onCancel
    }

    private static let listHeight: Double = 300

    public var body: some View {
        VStack(alignment: .leading, spacing: CASpacing.m.value) {
            Text("Add application")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Color.caText)

            searchField

            resultList

            if let error = model.errorMessage {
                IssueText(error)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: CASpacing.xs.value) {
                Button {
                    chooseBundle()
                } label: {
                    Label("Choose…", systemImage: "folder")
                }
                .buttonStyle(.ca(.secondary, size: .small))
                .help("Pick an application from a folder")
                Spacer()
                Button("Cancel", action: onCancel)
                    .buttonStyle(.ca(.secondary, size: .small))
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(CASpacing.l.value)
        .frame(width: 440)
        .background(Color.caSurface)
        // The search field takes the keyboard when the sheet opens; `onAppear` alone may run before the sheet's
        // window can take focus.
        .defaultFocus($searchFocused, true)
        .onAppear { searchFocused = true }
        .task { await model.refresh() }
    }

    private var searchField: some View {
        HStack(spacing: CASpacing.xs.value) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Color.caSecondaryText)
            TextField("Search applications", text: Binding(get: { model.query }, set: { model.query = $0 }),
                      prompt: Text("Search applications").foregroundStyle(Color.caCaption))
                .labelsHidden()
                .textFieldStyle(.plain)
                .font(.system(size: CAInputSpec.fontSize))
                .foregroundStyle(Color.caText)
                .focused($searchFocused)
                .onKeyPress(.downArrow) {
                    moveHighlight(by: 1)
                    return .handled
                }
                .onKeyPress(.upArrow) {
                    moveHighlight(by: -1)
                    return .handled
                }
                .onSubmit {
                    if let object = model.confirmHighlighted() { onPick(object) }
                }
        }
        .caInputChrome(focused: searchFocused || previewInteraction)
    }

    @ViewBuilder
    private var resultList: some View {
        let rows = model.results
        let shape = RoundedRectangle(cornerRadius: CARadius.xs.value, style: .continuous)
        Group {
            if let empty = model.emptyStateText {
                Text(empty)
                    .font(.system(size: 13))
                    .foregroundStyle(Color.caSecondaryText)
                    .multilineTextAlignment(.center)
                    .padding(CASpacing.l.value)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                                ResultRow(row: row, isHighlighted: index == model.highlightedIndex) {
                                    if let object = model.select(row) { onPick(object) }
                                }
                                .id(row.id)
                            }
                        }
                        .padding(CASpacing.xxs.value)
                    }
                    .onChange(of: scrollRequest) { _, request in
                        guard let request else { return }
                        proxy.scrollTo(request.rowID)
                    }
                }
            }
        }
        .frame(height: Self.listHeight)
        .background(shape.fill(Color.caSurface))
        .overlay(shape.strokeBorder(Color.caBorder, lineWidth: 1))
        .clipShape(shape)
    }

    /// Moves the keyboard highlight and scrolls to it. Only the arrow keys scroll and hover never moves the
    /// highlight, so a resting pointer cannot steal it while the list scrolls.
    private func moveHighlight(by offset: Int) {
        model.moveHighlight(by: offset)
        let rows = model.results
        guard let index = model.highlightedIndex, rows.indices.contains(index) else { return }
        scrollRequest = ScrollRequest(rowID: rows[index].id, serial: (scrollRequest?.serial ?? 0) + 1)
    }

    /// Opens a file panel in /Applications restricted to application bundles.
    private func chooseBundle() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = false
        panel.prompt = "Add"
        panel.message = "Choose an application"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if let object = model.pick(bundleURL: url) { onPick(object) }
    }
}

private struct ScrollRequest: Equatable {
    var rowID: String
    var serial: Int
}

/// One search result: icon, name, folder, and an "Added" mark for apps already in the list.
private struct ResultRow: View {
    let row: ApplicationPickerRow
    let isHighlighted: Bool
    let action: () -> Void
    /// Pointer over the row: an outline only; the keyboard highlight is unaffected.
    @State private var isHovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: CARadius.xs.value, style: .continuous)
        Button(action: action) {
            HStack(spacing: CASpacing.s.value) {
                ApplicationIcon(url: row.url)
                VStack(alignment: .leading, spacing: 1) {
                    Text(row.name)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(row.isAdded ? Color.caSecondaryText : Color.caText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(row.folder)
                        .font(.system(size: 11))
                        .foregroundStyle(Color.caCaption)
                        .lineLimit(1)
                }
                Spacer(minLength: CASpacing.xs.value)
                if row.isAdded {
                    Label("Added", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.caSecondaryText)
                }
            }
            .padding(.horizontal, CASpacing.s.value)
            .padding(.vertical, CASpacing.xs.value)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(shape.fill(isHighlighted ? Color.caSelection : Color.clear))
            .overlay(shape.strokeBorder(isHovered && !row.isAdded ? Color.caBorder : Color.clear, lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .disabled(row.isAdded)
        .help(row.isAdded ? "\(row.name) is already in the list" : "Add \(row.name)")
        .accessibilityAddTraits(isHighlighted ? .isSelected : [])
    }
}
