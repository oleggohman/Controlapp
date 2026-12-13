import AppKit
import SwiftUI
import ControlAppKit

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
        VStack(alignment: .leading, spacing: CASpacing.m.value) {
            CACard("Contexts") {
                SettingsRows {
                    Toggle(isOn: $model.allowMultipleActiveContexts) {
                        SettingLabel("Allow multiple active contexts",
                                     caption: "Activate every context that reaches the confidence threshold, not only the best one.")
                    }
                    HStack(spacing: CASpacing.s.value) {
                        SettingLabel("Configuration folder", caption: (model.configurationDirectory.path as NSString).abbreviatingWithTildeInPath)
                        Spacer(minLength: CASpacing.s.value)
                        Button("Reveal in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([model.configurationDirectory])
                        }
                        .buttonStyle(.ca(.secondary, size: .small))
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
        CACard {
            VStack(alignment: .leading, spacing: CASpacing.s.value) {
                toolbar
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            if rows.isEmpty {
                                Text("No events yet. Context switches, actions and errors appear here.")
                                    .foregroundStyle(Color.ca(.secondaryText))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, CASpacing.xl.value)
                            }
                            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                                if index > 0 {
                                    Rectangle()
                                        .fill(Color.ca(.separator))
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
                        withAnimation(.ca(.fast)) { proxy.scrollTo(newest, anchor: .top) }
                    }
                }
            }
        }
    }

    private var toolbar: some View {
        HStack(spacing: CASpacing.xs.value) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Event log")
                    .font(.system(size: CACardSpec.titleSize, weight: .semibold))
                    .foregroundStyle(Color.ca(.text))
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(model.hiddenEntryCount > 0 ? Color.ca(.warningText) : Color.ca(.secondaryText))
            }
            Spacer(minLength: CASpacing.s.value)
            Toggle("Detailed log", isOn: $model.showsDetailedLog)
                .toggleStyle(.checkbox)
                .controlSize(.small)
                .help(Self.detailedLogHelp)
            Button {
                model.isPaused.toggle()
            } label: {
                Label(model.isPaused ? "Resume" : "Pause",
                      systemImage: model.isPaused ? "play.fill" : "pause.fill")
            }
            .buttonStyle(.ca(.secondary, size: .small))
            .help(model.isPaused ? "Show new events again" : "Freeze the list while you read it")
            Button {
                model.clearLog()
            } label: {
                Label("Clear", systemImage: "trash")
            }
            .buttonStyle(.ca(.secondary, size: .small))
            .disabled(!model.canClearLog)
        }
    }

    /// Explains what the Detailed log checkbox adds to the list.
    static let detailedLogHelp = "Also show rule evaluations, source status changes, triggers, "
        + "switching decisions and action scheduling. The trace is recorded even while this is off."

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
        let tint = Self.tint(for: row.level)
        HStack(alignment: .firstTextBaseline, spacing: CASpacing.s.value) {
            Text(row.timeText)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Color.ca(.secondaryText))
                .frame(width: 72, alignment: .leading)
            Text(AdvancedSettingsModel.title(for: row.level).uppercased())
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(Self.textTint(for: row.level))
                .padding(.horizontal, CASpacing.xs.value)
                .padding(.vertical, 2)
                .background(Capsule().fill(tint.opacity(0.15)))
                .frame(width: 80, alignment: .leading)
            Text(row.message)
                .font(.system(size: 13))
                .foregroundStyle(row.level == .error ? Color.ca(.danger) : Color.ca(.text))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, CASpacing.xs.value)
        .padding(.vertical, CASpacing.xs.value)
        .accessibilityElement(children: .combine)
    }

    /// Badge fill colour per level (theme roles, so both appearances stay readable).
    private static func tint(for level: LogLevel) -> Color {
        switch level {
        case .info: Color.ca(.accent)
        case .warning: Color.ca(.warningLink)
        case .error: Color.ca(.danger)
        }
    }

    /// Badge text colour per level.
    private static func textTint(for level: LogLevel) -> Color {
        switch level {
        case .info: Color.ca(.accentText)
        case .warning: Color.ca(.warningText)
        case .error: Color.ca(.danger)
        }
    }
}
