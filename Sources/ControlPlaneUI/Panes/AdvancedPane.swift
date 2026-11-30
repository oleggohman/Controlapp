import AppKit
import SwiftUI
import ControlPlaneKit

/// Multiple active contexts, the configuration folder and the event log.
public struct AdvancedPane: View {
    @Bindable private var model: AdvancedSettingsModel

    public init(model: AdvancedSettingsModel) {
        self.model = model
    }

    public var body: some View {
        PaneContainer(.advanced) {
            AdvancedPaneContent(model: model)
        }
    }
}

/// The pane's cards without header or scrolling; rendered on its own by the snapshot tool.
public struct AdvancedPaneContent: View {
    @Bindable private var model: AdvancedSettingsModel

    public init(model: AdvancedSettingsModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CZSpacing.m.value) {
            CZCard("Contexts") {
                SettingsRows {
                    Toggle(isOn: $model.allowMultipleActiveContexts) {
                        SettingLabel("Allow multiple active contexts",
                                     caption: "Activate every context that reaches the confidence threshold, not only the best one.")
                    }
                    HStack(spacing: CZSpacing.s.value) {
                        SettingLabel("Configuration folder", caption: (model.configurationDirectory.path as NSString).abbreviatingWithTildeInPath)
                        Spacer(minLength: CZSpacing.s.value)
                        Button("Reveal in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([model.configurationDirectory])
                        }
                        .buttonStyle(.cz(.secondary, size: .small))
                    }
                }
            }
            EventLogCard(model: model)
        }
    }
}

/// Newest-first event log with pause and clear. While running, new entries scroll into view at the top.
private struct EventLogCard: View {
    @Bindable var model: AdvancedSettingsModel

    static let listHeight: Double = 320

    var body: some View {
        let rows = model.logRows
        CZCard {
            VStack(alignment: .leading, spacing: CZSpacing.s.value) {
                toolbar
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            if rows.isEmpty {
                                Text("No events yet. Context switches, actions and errors appear here.")
                                    .foregroundStyle(Color.czSecondaryText)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, CZSpacing.xl.value)
                            }
                            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                                if index > 0 {
                                    Rectangle()
                                        .fill(Color.czBorder)
                                        .frame(height: 1)
                                }
                                LogRowView(row: row)
                                    .id(row.id)
                            }
                        }
                    }
                    .frame(height: Self.listHeight)
                    .onChange(of: rows.first?.id) { _, newest in
                        guard !model.isPaused, let newest else { return }
                        withAnimation(.cz(.fast)) { proxy.scrollTo(newest, anchor: .top) }
                    }
                }
            }
        }
    }

    private var toolbar: some View {
        HStack(spacing: CZSpacing.xs.value) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Event log")
                    .font(.system(size: CZCardSpec.titleSize, weight: .semibold))
                    .foregroundStyle(Color.czText)
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(model.hiddenEntryCount > 0 ? Color(CZColorToken.orange) : Color.czSecondaryText)
            }
            Spacer(minLength: CZSpacing.s.value)
            Button {
                model.isPaused.toggle()
            } label: {
                Label(model.isPaused ? "Resume" : "Pause",
                      systemImage: model.isPaused ? "play.fill" : "pause.fill")
            }
            .buttonStyle(.cz(.secondary, size: .small))
            .help(model.isPaused ? "Show new events again" : "Freeze the list while you read it")
            Button {
                model.clearLog()
            } label: {
                Label("Clear", systemImage: "trash")
            }
            .buttonStyle(.cz(.secondary, size: .small))
            .disabled(model.logRows.isEmpty && model.hiddenEntryCount == 0)
        }
    }

    private var subtitle: String {
        let hidden = model.hiddenEntryCount
        if model.isPaused {
            return hidden > 0 ? "Paused · \(hidden) new hidden" : "Paused · \(model.logSummary)"
        }
        return "\(model.logSummary), newest first"
    }
}

/// Time, level badge and message of one log entry.
private struct LogRowView: View {
    let row: LogRow

    var body: some View {
        let tint = Color(AdvancedSettingsModel.color(for: row.level))
        HStack(alignment: .firstTextBaseline, spacing: CZSpacing.s.value) {
            Text(row.timeText)
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(Color.czSecondaryText)
                .frame(width: 64, alignment: .leading)
            Text(AdvancedSettingsModel.title(for: row.level).uppercased())
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(tint)
                .padding(.horizontal, CZSpacing.xs.value)
                .padding(.vertical, 2)
                .background(Capsule().fill(tint.opacity(0.15)))
                .frame(width: 80, alignment: .leading)
            Text(row.message)
                .font(.system(size: 13))
                .foregroundStyle(row.level == .error ? Color.czDangerText : Color.czText)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, CZSpacing.xs.value)
        .padding(.vertical, CZSpacing.xs.value)
        .accessibilityElement(children: .combine)
    }
}
