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
        VStack(alignment: .leading, spacing: CZSpacing.m.value) {
            Text(model.summaryText)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.czSecondaryText)
            CZCard {
                VStack(alignment: .leading, spacing: 0) {
                    SourceTableHeader()
                    if rows.isEmpty {
                        Text("No evidence sources are available.")
                            .foregroundStyle(Color.czSecondaryText)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, CZSpacing.xl.value)
                    }
                    ForEach(rows) { row in
                        Rectangle()
                            .fill(Color.czBorder)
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
        HStack(spacing: CZSpacing.s.value) {
            Color.clear.frame(width: SourceColumn.icon, height: 1)
            Text("SOURCE").frame(maxWidth: .infinity, alignment: .leading)
            Text("RULES").frame(width: SourceColumn.rules, alignment: .leading)
            Text("STATUS").frame(width: SourceColumn.status, alignment: .leading)
            Text("ON").frame(width: SourceColumn.enabled, alignment: .center)
        }
        .font(.system(size: 10, weight: .semibold))
        .tracking(0.6)
        .foregroundStyle(Color.czSecondaryText)
        .padding(.horizontal, CZSpacing.xs.value)
        .padding(.vertical, CZSpacing.xs.value)
    }
}

/// One source: icon, name with rule types, rule count, status (with "Grant access") and enable switch.
private struct SourceRowView: View {
    let row: SourceRow
    @Binding var enabled: Bool

    var body: some View {
        HStack(alignment: .center, spacing: CZSpacing.s.value) {
            Image(systemName: Self.symbol(for: row.id))
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color(row.enabled ? CZColorToken.blue : CZColorToken.lightGray))
                .frame(width: SourceColumn.icon, height: SourceColumn.icon)
                .background(Circle().fill(Color(CZColorToken.blue).opacity(row.enabled ? 0.12 : 0.05)))
            VStack(alignment: .leading, spacing: 2) {
                Text(row.name)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(row.enabled ? Color.czText : Color.czSecondaryText)
                    .lineLimit(1)
                Text(row.ruleTypesText)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.czSecondaryText)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(row.ruleCountText)
                .font(.system(size: 13, weight: .medium).monospacedDigit())
                .foregroundStyle(row.ruleCount > 0 ? Color.czText : Color.czCaption)
                .frame(width: SourceColumn.rules, alignment: .leading)
            status
                .frame(width: SourceColumn.status, alignment: .leading)
            Toggle("Enabled", isOn: $enabled)
                .toggleStyle(.czSwitch)
                .labelsHidden()
                .frame(width: SourceColumn.enabled)
        }
        .padding(.horizontal, CZSpacing.xs.value)
        .padding(.vertical, CZSpacing.xs.value)
        .frame(minHeight: 52)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(row.name), \(row.ruleCountText), \(row.statusText)")
    }

    @ViewBuilder
    private var status: some View {
        VStack(alignment: .leading, spacing: CZSpacing.xxs.value) {
            HStack(spacing: CZSpacing.xxs.value) {
                Circle()
                    .fill(Color(Self.color(for: row.state)))
                    .frame(width: 8, height: 8)
                Text(row.statusText)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Self.textColor(for: row.state))
            }
            if let detail = row.statusDetail {
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.czSecondaryText)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(detail)
            }
            if row.needsAccess {
                Button(EvidenceSourcesModel.grantAccessTitle) {
                    NSWorkspace.shared.open(EvidenceSourcesModel.locationServicesSettingsURL)
                }
                .buttonStyle(.cz(.secondary, size: .small))
            }
        }
    }

    static func color(for state: SourceRowState) -> CZColorToken {
        switch state {
        case .ok: .blue
        case .noData: .lightGray
        case .unauthorized: .orange
        case .off: .mutedGray
        }
    }

    static func textColor(for state: SourceRowState) -> Color {
        switch state {
        case .ok: Color.czText
        case .noData, .off: Color.czSecondaryText
        case .unauthorized: Color(CZColorToken.orange)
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
