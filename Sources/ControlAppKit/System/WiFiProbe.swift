import CoreWLAN
import Foundation

/// A Wi-Fi network as seen by an interface. Names are `nil` when macOS withholds them
/// (no Location permission) or the network is hidden.
public struct WiFiNetwork: Hashable, Sendable {
    public var ssid: String?
    public var bssid: String?

    public init(ssid: String?, bssid: String?) {
        self.ssid = ssid
        self.bssid = bssid
    }
}

/// Reads Wi-Fi state. Calls may block (scans take seconds), so callers await them off the main actor.
public protocol WiFiProbe: Sendable {
    /// Networks the Wi-Fi interfaces are associated with (empty when disconnected);
    /// `nil` when the Mac has no Wi-Fi interface.
    func currentNetworks() async -> [WiFiNetwork]?
    /// Networks visible in a fresh scan; empty on failure.
    func nearbyNetworks() async -> [WiFiNetwork]
}

/// `WiFiProbe` backed by CoreWLAN. Thin adapter, not unit-tested.
public struct CoreWLANWiFiProbe: WiFiProbe {
    public init() {}

    public func currentNetworks() async -> [WiFiNetwork]? {
        guard let interfaces = CWWiFiClient.shared().interfaces(), !interfaces.isEmpty else { return nil }
        return interfaces.compactMap { interface in
            // An interface that is off or not associated reports neither name nor BSSID.
            guard interface.powerOn(), interface.ssid() != nil || interface.bssid() != nil else { return nil }
            return WiFiNetwork(ssid: interface.ssid(), bssid: interface.bssid())
        }
    }

    public func nearbyNetworks() async -> [WiFiNetwork] {
        guard let interfaces = CWWiFiClient.shared().interfaces() else { return [] }
        var networks: [WiFiNetwork] = []
        for interface in interfaces where interface.powerOn() {
            guard let found = try? interface.scanForNetworks(withSSID: nil) else { continue }
            networks += found.map { WiFiNetwork(ssid: $0.ssid, bssid: $0.bssid) }
        }
        return networks
    }
}

extension CoreWLANWiFiProbe {
    /// Turns the default Wi-Fi interface's radio on or off. Throws `ActionError.failed` when there is no
    /// Wi-Fi interface or CoreWLAN refuses.
    public func setPower(_ on: Bool) throws {
        guard let interface = CWWiFiClient.shared().interface() else {
            throw ActionError.failed("No Wi-Fi interface")
        }
        do {
            try interface.setPower(on)
        } catch {
            throw ActionError.failed(error.localizedDescription)
        }
    }
}
