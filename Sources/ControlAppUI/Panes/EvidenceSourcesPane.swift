import AppKit
import SwiftUI
import ControlAppKit

/// Every evidence source with its status and rule usage; turn sources on or off, grant access.
public struct EvidenceSourcesPane: View {
    @Bindable private var model: EvidenceSourcesModel

    public init(model: EvidenceSourcesModel) {
        self.model = model
    }

    public var body: some View {
        PaneContainer(.evidenceSources) {
            EvidenceSourcesPaneContent(model: model)
        }
    }
}

/// The pane's source list without header or scrolling; rendered on its own by the snapshot tool.
public struct EvidenceSourcesPaneContent: View {
    @Bindable private var model: EvidenceSourcesModel

    public init(model: EvidenceSourcesModel) {
        self.model = model
    }

    public var body: some View {
        let rows = model.rows
        VStack(alignment: .leading, spacing: CASpacing.m.value) {
            Text(model.summaryText)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.ca(.secondaryText))
            ForEach(rows.filter(\.needsAccess)) { row in
                CAAlertBanner(.warning, title: "\(row.name): \(row.statusText)", message: row.statusDetail,
                              actionTitle: EvidenceSourcesModel.grantAccessTitle) {
                    NSWorkspace.shared.open(EvidenceSourcesModel.locationServicesSettingsURL)
                }
            }
            CACard {
                VStack(alignment: .leading, spacing: 0) {
                    SourceTableHeader()
                    if rows.isEmpty {
                        Text("No evidence sources are available.")
                            .foregroundStyle(Color.ca(.secondaryText))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, CASpacing.xl.value)
                    }
                    ForEach(rows) { row in
                        Rectangle()
                            .fill(Color.ca(.separator))
                            .frame(height: 1)
                        SourceRowView(
                            row: row,
                            enabled: Binding(get: { row.enabled }, set: { model.setEnabled($0, for: row.id) })
                        )
                    }
                }
            }
        }
    }
}

/// Column widths shared by the header and the rows.
private enum SourceColumn {
    static let icon: Double = 32
    static let rules: Double = 80
    static let status: Double = 200
    static let enabled: Double = 48
}

private struct SourceTableHeader: View {
    var body: some View {
        HStack(spacing: CASpacing.s.value) {
            Color.clear.frame(width: SourceColumn.icon, height: 1)
            Text("SOURCE").frame(maxWidth: .infinity, alignment: .leading)
            Text("RULES").frame(width: SourceColumn.rules, alignment: .leading)
            Text("STATUS").frame(width: SourceColumn.status, alignment: .leading)
            Text("ON").frame(width: SourceColumn.enabled, alignment: .center)
        }
        .font(.system(size: 10, weight: .semibold))
        .tracking(0.6)
        .foregroundStyle(Color.ca(.secondaryText))
        .padding(.horizontal, CASpacing.xs.value)
        .padding(.vertical, CASpacing.xs.value)
    }
}

/// One source: icon, name with rule types, rule count, status (with "Grant access") and enable switch.
private struct SourceRowView: View {
    let row: SourceRow
    @Binding var enabled: Bool

    var body: some View {
        HStack(alignment: .center, spacing: CASpacing.s.value) {
            Image(systemName: Self.symbol(for: row.id))
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color.ca(row.enabled ? .accentText : .tertiaryText))
                .frame(width: SourceColumn.icon, height: SourceColumn.icon)
                .background(Circle().fill(Color.ca(row.enabled ? .accentSoft : .panelSunken)))
            VStack(alignment: .leading, spacing: 2) {
                Text(row.name)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(row.enabled ? Color.ca(.text) : Color.ca(.secondaryText))
                    .lineLimit(1)
                Text(row.ruleTypesText)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.ca(.secondaryText))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(row.ruleCountText)
                .font(.system(size: 13, weight: .medium).monospacedDigit())
                .foregroundStyle(row.ruleCount > 0 ? Color.ca(.text) : Color.ca(.tertiaryText))
                .frame(width: SourceColumn.rules, alignment: .leading)
            status
                .frame(width: SourceColumn.status, alignment: .leading)
            Toggle("Enabled", isOn: $enabled)
                .toggleStyle(.caSwitch)
                .labelsHidden()
                .frame(width: SourceColumn.enabled)
        }
        .padding(.horizontal, CASpacing.xs.value)
        .padding(.vertical, CASpacing.xs.value)
        .frame(minHeight: 52)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(row.name), \(row.ruleCountText), \(row.statusText)")
    }

    @ViewBuilder
    private var status: some View {
        VStack(alignment: .leading, spacing: CASpacing.xxs.value) {
            HStack(spacing: CASpacing.xxs.value) {
                Circle()
                    .fill(Self.color(for: row.state))
                    .frame(width: 8, height: 8)
                Text(row.statusText)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Self.textColor(for: row.state))
            }
            if let detail = row.statusDetail, !row.needsAccess {
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.ca(.secondaryText))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(detail)
            }
        }
    }

    static func color(for state: SourceRowState) -> Color {
        switch state {
        case .ok: Color.ca(.accent)
        case .noData, .off: Color.ca(.tertiaryText)
        case .unauthorized: Color.ca(.warningLink)
        }
    }

    static func textColor(for state: SourceRowState) -> Color {
        switch state {
        case .ok: Color.ca(.text)
        case .noData, .off: Color.ca(.secondaryText)
        case .unauthorized: Color.ca(.warningText)
        }
    }

    static func symbol(for id: SourceID) -> String {
        switch id {
        case .wifi: "wifi"
        case .ipAddress: "network"
        case .timeOfDay: "clock"
        case .contextEvidence: "square.stack.3d.up"
        case .shellScript: "terminal"
        case .hostAvailability: "server.rack"
        case .runningApplication: "app.badge"
        case .activeApplication: "macwindow"
        case .power: "powerplug"
        case .monitor: "display"
        case .mountedVolume: "externaldrive"
        case .usb: "cable.connector"
        case .audioOutput: "speaker.wave.2"
        case .microphone: "mic.fill"
        default: "antenna.radiowaves.left.and.right"
        }
    }
}
