import Foundation
import Observation

/// Shown state of an evidence source row.
public enum SourceRowState: Hashable, Sendable {
    case ok
    case noData
    /// Needs a permission; shown even when the source is off so access can be granted first.
    case unauthorized
    /// Turned off by the user.
    case off
}

/// One line of the Evidence Sources list.
public struct SourceRow: Identifiable, Hashable, Sendable {
    public var id: SourceID
    public var name: String
    /// Titles of the rule types the source evaluates, e.g. ["Wi-Fi network", "Wi-Fi access point"].
    public var ruleTypeTitles: [String]
    /// Number of configured rules evaluated by this source.
    public var ruleCount: Int
    public var enabled: Bool
    public var state: SourceRowState
    /// Why the source is unauthorized; nil otherwise.
    public var statusDetail: String?

    public var ruleTypesText: String { ruleTypeTitles.joined(separator: ", ") }

    public var ruleCountText: String {
        switch ruleCount {
        case 0: "No rules"
        case 1: "1 rule"
        default: "\(ruleCount) rules"
        }
    }

    public var statusText: String {
        switch state {
        case .ok: "OK"
        case .noData: "No data yet"
        case .unauthorized: "Unauthorized"
        case .off: "Turned off"
        }
    }

    /// The row offers "Grant access" (a link to System Settings).
    public var needsAccess: Bool { state == .unauthorized }

    /// Title of the pane's access banner, e.g. "Wi-Fi: Unauthorized".
    public var bannerTitle: String {
        "\(name): \(statusText)"
    }
}

/// Backs the Evidence Sources pane: one row per registered source with status and rule usage, and
/// turning sources on or off through the coordinator's settings.
@MainActor
@Observable
public final class EvidenceSourcesModel {
    public static let grantAccessTitle = "Grant access"
    /// Privacy & Security › Location Services in System Settings (Wi-Fi names need Location access).
    public static let locationServicesSettingsURL =
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices")!

    @ObservationIgnored public let coordinator: ControlAppCoordinator

    public init(coordinator: ControlAppCoordinator) {
        self.coordinator = coordinator
    }

    private var registry: SourceRegistry { coordinator.registry }

    public var rows: [SourceRow] {
        // Read observed state so the list refreshes after each tick (statuses change on refresh).
        _ = coordinator.confidences
        let enabledSources = coordinator.settings.enabledSources
        var ruleCounts: [SourceID: Int] = [:]
        for rule in coordinator.rules {
            if let source = registry.source(for: rule.type) {
                ruleCounts[source.id, default: 0] += 1
            }
        }
        return registry.sources.map { source in
            let enabled = enabledSources.contains(source.id)
            var state: SourceRowState
            var detail: String?
            switch source.status {
            case .ok: state = .ok
            case .noData: state = .noData
            case .unauthorized(let reason):
                state = .unauthorized
                detail = reason
            }
            if !enabled, state != .unauthorized {
                state = .off
            }
            return SourceRow(
                id: source.id,
                name: source.name,
                ruleTypeTitles: source.ruleTypes.map { RuleTypeInfo.info(for: $0)?.title ?? $0.rawValue },
                ruleCount: ruleCounts[source.id] ?? 0,
                enabled: enabled,
                state: state,
                statusDetail: detail
            )
        }
    }

    /// "3 of 13 sources on".
    public var summaryText: String {
        let enabled = coordinator.settings.enabledSources
        let ids = registry.sources.map(\.id)
        return "\(ids.filter(enabled.contains).count) of \(ids.count) sources on"
    }

    /// Turns a registered source on or off; unknown IDs are ignored.
    public func setEnabled(_ enabled: Bool, for sourceID: SourceID) {
        guard registry.source(id: sourceID) != nil else { return }
        var settings = coordinator.settings
        if enabled {
            settings.enabledSources.insert(sourceID)
        } else {
            settings.enabledSources.remove(sourceID)
        }
        guard settings != coordinator.settings else { return }
        coordinator.updateSettings(settings)
    }
}
