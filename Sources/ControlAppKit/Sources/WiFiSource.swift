import Foundation

/// Matches the Wi-Fi network the Mac is connected to.
///
/// Rule types: `wifiSSID` (parameter `ssid`, exact network name) and `wifiBSSID` (parameter `bssid`,
/// access-point MAC "aa:bb:cc:dd:ee:ff", case-insensitive). macOS only reveals network names with
/// Location permission, so without it the source reports `.unauthorized` and evaluates nothing.
@MainActor
public final class WiFiSource: EvidenceSource {
    public static let unauthorizedReason =
        "Location access is required to read Wi-Fi network names. Grant it in System Settings › Privacy & Security › Location Services."

    public let id: SourceID = .wifi
    public let name = "Wi-Fi"
    public let ruleTypes: [RuleType] = [.wifiSSID, .wifiBSSID]

    private let probe: any WiFiProbe
    private let authorizer: any LocationAuthorizer
    /// Associated networks from the last refresh; `nil` = not refreshed yet or no Wi-Fi hardware.
    private var current: [WiFiNetwork]?
    /// Networks from the last scan, used for suggestions only.
    private var nearby: [WiFiNetwork] = []

    public init(probe: any WiFiProbe = CoreWLANWiFiProbe(), authorizer: any LocationAuthorizer) {
        self.probe = probe
        self.authorizer = authorizer
    }

    public var status: SourceStatus {
        guard authorizer.authorization == .authorized else { return .unauthorized(Self.unauthorizedReason) }
        return current == nil ? .noData : .ok
    }

    /// Asks for Location permission if the user has not decided yet.
    public func start() {
        if authorizer.authorization == .notDetermined {
            authorizer.requestAuthorization()
        }
    }

    public func stop() {
        current = nil
        nearby = []
    }

    public func refresh() async {
        guard authorizer.authorization == .authorized else {
            // Names are withheld anyway; drop stale data so nothing leaks past a revoked permission.
            current = nil
            nearby = []
            return
        }
        current = await probe.currentNetworks()
    }

    /// Scans for nearby networks (slow) so `suggestions()` can offer them.
    public func scanNearby() async {
        guard authorizer.authorization == .authorized else { return }
        nearby = await probe.nearbyNetworks()
    }

    public func matches(_ rule: Rule) -> Bool? {
        guard status == .ok, let current else { return nil }
        switch rule.type {
        case .wifiSSID:
            // TODO(task 5): evaluate every object (ANY); today only the first object is used.
            guard let ssid = rule.objects.first?["ssid"], !ssid.isEmpty else { return nil }
            return current.contains { $0.ssid == ssid }
        case .wifiBSSID:
            guard let bssid = Self.normalizedBSSID(rule.objects.first?["bssid"]) else { return nil }
            return current.contains { Self.normalizedBSSID($0.bssid) == bssid }
        default:
            return nil
        }
    }

    public func suggestions() -> [RuleSuggestion] {
        guard status == .ok else { return [] }
        let networks = (current ?? []) + nearby
        var ssids: [String] = []
        var bssids: [(bssid: String, ssid: String?)] = []
        for network in networks {
            if let ssid = network.ssid, !ssid.isEmpty, !ssids.contains(ssid) {
                ssids.append(ssid)
            }
            if let bssid = Self.normalizedBSSID(network.bssid), !bssids.contains(where: { $0.bssid == bssid }) {
                bssids.append((bssid, network.ssid))
            }
        }
        return ssids.map {
            RuleSuggestion(type: .wifiSSID, parameter: ["ssid": $0], description: "Wi-Fi network \($0)")
        } + bssids.map { entry in
            let label = entry.ssid.map { " (\($0))" } ?? ""
            return RuleSuggestion(type: .wifiBSSID, parameter: ["bssid": entry.bssid],
                                  description: "Wi-Fi access point \(entry.bssid)\(label)")
        }
    }

    /// "A:bb:0C:…" → "0a:bb:0c:…"; `nil` unless six 1–2 digit hex octets.
    static func normalizedBSSID(_ text: String?) -> String? {
        guard let parts = text?.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false),
              parts.count == 6
        else { return nil }
        var octets: [String] = []
        for part in parts {
            guard (1...2).contains(part.count), part.allSatisfy(\.isHexDigit), part.allSatisfy(\.isASCII) else { return nil }
            let lower = part.lowercased()
            octets.append(lower.count == 1 ? "0" + lower : lower)
        }
        return octets.joined(separator: ":")
    }
}
