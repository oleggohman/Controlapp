import Foundation
import Testing
@testable import ControlPlaneKit

// MARK: - Fakes

/// Returns canned Wi-Fi data; `current == nil` means no Wi-Fi hardware.
final class FakeWiFiProbe: WiFiProbe, @unchecked Sendable {
    private let lock = NSLock()
    private var _current: [WiFiNetwork]?
    private var _nearby: [WiFiNetwork]
    private var _scans = 0

    init(current: [WiFiNetwork]?, nearby: [WiFiNetwork] = []) {
        _current = current
        _nearby = nearby
    }

    var current: [WiFiNetwork]? {
        get { lock.withLock { _current } }
        set { lock.withLock { _current = newValue } }
    }

    var scans: Int { lock.withLock { _scans } }

    func currentNetworks() async -> [WiFiNetwork]? {
        lock.withLock { _current }
    }

    func nearbyNetworks() async -> [WiFiNetwork] {
        lock.withLock {
            _scans += 1
            return _nearby
        }
    }
}

@MainActor
final class FakeLocationAuthorizer: LocationAuthorizer {
    var authorization: LocationAuthorization
    private(set) var requests = 0

    init(_ authorization: LocationAuthorization) {
        self.authorization = authorization
    }

    func requestAuthorization() {
        requests += 1
    }
}

final class FakeInterfaceProbe: InterfaceProbe, @unchecked Sendable {
    private let lock = NSLock()
    private var _addresses: [InterfaceAddress]

    init(_ addresses: [InterfaceAddress]) {
        _addresses = addresses
    }

    var addresses: [InterfaceAddress] {
        get { lock.withLock { _addresses } }
        set { lock.withLock { _addresses = newValue } }
    }

    func interfaceAddresses() async -> [InterfaceAddress] {
        lock.withLock { _addresses }
    }
}

// MARK: - Wi-Fi

@Suite("Wi-Fi source")
@MainActor
struct WiFiSourceTests {
    let home = WiFiNetwork(ssid: "HomeNet", bssid: "aa:bb:cc:dd:ee:01")
    let office = WiFiNetwork(ssid: "Office", bssid: "aa:bb:cc:dd:ee:02")

    private func ssidRule(_ ssid: String) -> Rule {
        Rule(type: .wifiSSID, parameter: ["ssid": ssid], contextID: UUID())
    }

    private func bssidRule(_ bssid: String) -> Rule {
        Rule(type: .wifiBSSID, parameter: ["bssid": bssid], contextID: UUID())
    }

    private func source(current: [WiFiNetwork]?, nearby: [WiFiNetwork] = [],
                        auth: LocationAuthorization = .authorized) -> (WiFiSource, FakeWiFiProbe, FakeLocationAuthorizer) {
        let probe = FakeWiFiProbe(current: current, nearby: nearby)
        let authorizer = FakeLocationAuthorizer(auth)
        return (WiFiSource(probe: probe, authorizer: authorizer), probe, authorizer)
    }

    @Test("SSID matches the connected network only (exact, case-sensitive)")
    func ssidMatch() async {
        let (wifi, _, _) = source(current: [home])
        await wifi.refresh()
        #expect(wifi.status == .ok)
        #expect(wifi.matches(ssidRule("HomeNet")) == true)
        #expect(wifi.matches(ssidRule("homenet")) == false)
        #expect(wifi.matches(ssidRule("Office")) == false)
    }

    @Test("BSSID match ignores case and leading-zero differences")
    func bssidMatch() async {
        let (wifi, _, _) = source(current: [WiFiNetwork(ssid: "HomeNet", bssid: "a:bb:cc:dd:ee:1")])
        await wifi.refresh()
        #expect(wifi.matches(bssidRule("0A:BB:CC:DD:EE:01")) == true)
        #expect(wifi.matches(bssidRule("aa:bb:cc:dd:ee:02")) == false)
    }

    @Test("Any connected interface may match")
    func multipleInterfaces() async {
        let (wifi, _, _) = source(current: [home, office])
        await wifi.refresh()
        #expect(wifi.matches(ssidRule("Office")) == true)
    }

    @Test("Disconnected Wi-Fi does not match but has data")
    func disconnected() async {
        let (wifi, _, _) = source(current: [])
        await wifi.refresh()
        #expect(wifi.status == .ok)
        #expect(wifi.matches(ssidRule("HomeNet")) == false)
    }

    @Test("No data before refresh or without Wi-Fi hardware")
    func noData() async {
        let (wifi, _, _) = source(current: [home])
        #expect(wifi.status == .noData)
        #expect(wifi.matches(ssidRule("HomeNet")) == nil)

        let (noHardware, _, _) = source(current: nil)
        await noHardware.refresh()
        #expect(noHardware.status == .noData)
        #expect(noHardware.matches(ssidRule("HomeNet")) == nil)
    }

    @Test("Empty or malformed parameters cannot be evaluated")
    func badParameters() async {
        let (wifi, _, _) = source(current: [home])
        await wifi.refresh()
        #expect(wifi.matches(ssidRule("")) == nil)
        #expect(wifi.matches(bssidRule("not-a-mac")) == nil)
        #expect(wifi.matches(Rule(type: .wifiSSID, contextID: UUID())) == nil)
    }

    @Test("Unauthorized location → status unauthorized, no match")
    func unauthorized() async {
        for auth in [LocationAuthorization.denied, .restricted, .notDetermined] {
            let (wifi, _, _) = source(current: [home], auth: auth)
            await wifi.refresh()
            guard case .unauthorized = wifi.status else {
                Issue.record("expected unauthorized for \(auth), got \(wifi.status)")
                continue
            }
            #expect(wifi.matches(ssidRule("HomeNet")) == nil)
            #expect(wifi.suggestions().isEmpty)
        }
    }

    @Test("Registry ignores Wi-Fi rules while unauthorized")
    func registryUnauthorized() async {
        let (wifi, _, _) = source(current: [home], auth: .denied)
        await wifi.refresh()
        let registry = SourceRegistry(sources: [wifi])
        #expect(registry.match(ssidRule("HomeNet"), enabledSources: [.wifi]) == nil)
    }

    @Test("Granting access later makes rules evaluable")
    func authorizationChange() async {
        let (wifi, _, authorizer) = source(current: [home], auth: .notDetermined)
        await wifi.refresh()
        #expect(wifi.matches(ssidRule("HomeNet")) == nil)
        authorizer.authorization = .authorized
        await wifi.refresh()
        #expect(wifi.status == .ok)
        #expect(wifi.matches(ssidRule("HomeNet")) == true)
    }

    @Test("start() requests authorization only when not determined")
    func startRequestsAuthorization() {
        let (undetermined, _, auth1) = source(current: [], auth: .notDetermined)
        undetermined.start()
        #expect(auth1.requests == 1)

        let (denied, _, auth2) = source(current: [], auth: .denied)
        denied.start()
        let (granted, _, auth3) = source(current: [], auth: .authorized)
        granted.start()
        #expect(auth2.requests == 0)
        #expect(auth3.requests == 0)
    }

    @Test("Suggestions list connected and nearby networks, deduplicated, SSID and BSSID")
    func suggestions() async {
        let nearbyHome = WiFiNetwork(ssid: "HomeNet", bssid: "aa:bb:cc:dd:ee:09")
        let hidden = WiFiNetwork(ssid: nil, bssid: nil)
        let (wifi, probe, _) = source(current: [home], nearby: [office, nearbyHome, hidden])
        await wifi.refresh()
        #expect(probe.scans == 0)
        await wifi.scanNearby()
        #expect(probe.scans == 1)

        let suggestions = wifi.suggestions()
        let ssids = suggestions.filter { $0.type == .wifiSSID }.compactMap { $0.parameter["ssid"] }
        let bssids = suggestions.filter { $0.type == .wifiBSSID }.compactMap { $0.parameter["bssid"] }
        #expect(ssids == ["HomeNet", "Office"])
        #expect(bssids == ["aa:bb:cc:dd:ee:01", "aa:bb:cc:dd:ee:02", "aa:bb:cc:dd:ee:09"])
        #expect(suggestions.allSatisfy { !$0.description.isEmpty })
    }
}

// MARK: - IP address

@Suite("IP address source")
@MainActor
struct IPAddressSourceTests {
    private func rule(_ network: String) -> Rule {
        Rule(type: .ipAddress, parameter: ["network": network], contextID: UUID())
    }

    private func source(_ addresses: [InterfaceAddress]) async -> IPAddressSource {
        let ip = IPAddressSource(probe: FakeInterfaceProbe(addresses))
        await ip.refresh()
        return ip
    }

    let addresses = [
        InterfaceAddress(interface: "en0", address: "192.168.1.42"),
        InterfaceAddress(interface: "en0", address: "fd12:3456:789a:1::42"),
    ]

    @Test("IPv4 CIDR match")
    func ipv4CIDR() async {
        let ip = await source(addresses)
        #expect(ip.status == .ok)
        #expect(ip.matches(rule("192.168.1.0/24")) == true)
        #expect(ip.matches(rule("192.168.0.0/16")) == true)
        #expect(ip.matches(rule("192.168.1.40/30")) == true)
        #expect(ip.matches(rule("192.168.1.44/30")) == false)
        #expect(ip.matches(rule("10.0.0.0/8")) == false)
        #expect(ip.matches(rule("0.0.0.0/0")) == true)
    }

    @Test("Plain address = exact match; whitespace tolerated")
    func exactAddress() async {
        let ip = await source(addresses)
        #expect(ip.matches(rule("192.168.1.42")) == true)
        #expect(ip.matches(rule(" 192.168.1.42/32 ")) == true)
        #expect(ip.matches(rule("192.168.1.43")) == false)
    }

    @Test("IPv6 prefix match")
    func ipv6Prefix() async {
        let ip = await source(addresses)
        #expect(ip.matches(rule("fd12:3456:789a:1::/64")) == true)
        #expect(ip.matches(rule("fd12::/16")) == true)
        #expect(ip.matches(rule("fd12:3456:789a:2::/64")) == false)
        #expect(ip.matches(rule("FD12:3456:789A:1::42")) == true)
    }

    @Test("IPv4 rule never matches an IPv6 address and vice versa")
    func familyMismatch() async {
        let ip = await source([InterfaceAddress(interface: "en0", address: "::ffff:0:0")])
        #expect(ip.matches(rule("0.0.0.0/0")) == false)
        let ip4 = await source([InterfaceAddress(interface: "en0", address: "10.0.0.1")])
        #expect(ip4.matches(rule("::/0")) == false)
    }

    @Test("Malformed networks cannot be evaluated")
    func malformed() async {
        let ip = await source(addresses)
        for bad in ["", "192.168.1.0/33", "fd12::/129", "192.168.1/24", "host.example", "10.0.0.0/-1", "10.0.0.0/"] {
            #expect(ip.matches(rule(bad)) == nil, "\(bad)")
        }
    }

    @Test("No data before first refresh; no addresses → no match")
    func noData() async {
        let ip = IPAddressSource(probe: FakeInterfaceProbe(addresses))
        #expect(ip.status == .noData)
        #expect(ip.matches(rule("192.168.1.0/24")) == nil)

        let empty = await source([])
        #expect(empty.status == .ok)
        #expect(empty.matches(rule("192.168.1.0/24")) == false)
    }

    @Test("Refresh picks up address changes")
    func addressChange() async {
        let probe = FakeInterfaceProbe(addresses)
        let ip = IPAddressSource(probe: probe)
        await ip.refresh()
        #expect(ip.matches(rule("192.168.1.0/24")) == true)
        probe.addresses = [InterfaceAddress(interface: "en0", address: "10.1.2.3")]
        await ip.refresh()
        #expect(ip.matches(rule("192.168.1.0/24")) == false)
        #expect(ip.matches(rule("10.0.0.0/8")) == true)
    }

    @Test("Suggestions: /24 network for IPv4, /64 prefix for IPv6, deduplicated")
    func suggestions() async {
        let ip = await source(addresses + [InterfaceAddress(interface: "en1", address: "192.168.1.7")])
        let networks = ip.suggestions().compactMap { $0.parameter["network"] }
        #expect(networks == ["192.168.1.0/24", "fd12:3456:789a:1::/64"])
        #expect(ip.suggestions().allSatisfy { $0.type == .ipAddress && !$0.description.isEmpty })
    }
}

// MARK: - CIDR parsing

@Suite("IP network parsing")
struct IPNetworkTests {
    @Test("Parses IPv4 and IPv6 with default full-length prefix")
    func parse() {
        #expect(IPNetwork("10.0.0.1")?.prefixLength == 32)
        #expect(IPNetwork("::1")?.prefixLength == 128)
        #expect(IPNetwork("10.0.0.0/8")?.prefixLength == 8)
        #expect(IPNetwork("10.0.0.0/8")?.contains("10.255.0.1") == true)
        #expect(IPNetwork("10.0.0.0/8")?.contains("garbage") == false)
    }

    @Test("Network string masks host bits")
    func networkString() {
        #expect(IPNetwork(address: "192.168.1.42", prefixLength: 24)?.description == "192.168.1.0/24")
        #expect(IPNetwork(address: "fd12:3456:789a:1::42", prefixLength: 64)?.description == "fd12:3456:789a:1::/64")
    }
}

// MARK: - Registry factory

@Suite("System sources factory")
@MainActor
struct SystemSourcesFactoryTests {
    @Test("Registers Wi-Fi and IP address sources with injected probes")
    func factory() async {
        let sources = SourceRegistry.systemSources(
            wifiProbe: FakeWiFiProbe(current: [WiFiNetwork(ssid: "HomeNet", bssid: nil)]),
            locationAuthorizer: FakeLocationAuthorizer(.authorized),
            interfaceProbe: FakeInterfaceProbe([InterfaceAddress(interface: "en0", address: "10.0.0.1")]),
            workspaceProbe: FakeWorkspaceProbe(running: [])
        )
        let registry = SourceRegistry(sources: sources)
        #expect(registry.allSourceIDs.isSuperset(of: [.wifi, .ipAddress]))
        #expect(registry.source(for: .wifiSSID)?.id == .wifi)
        #expect(registry.source(for: .wifiBSSID)?.id == .wifi)
        #expect(registry.source(for: .ipAddress)?.id == .ipAddress)

        await registry.refresh(enabledSources: registry.allSourceIDs)
        let ssid = Rule(type: .wifiSSID, parameter: ["ssid": "HomeNet"], contextID: UUID())
        let ip = Rule(type: .ipAddress, parameter: ["network": "10.0.0.0/8"], contextID: UUID())
        #expect(registry.match(ssid, enabledSources: registry.allSourceIDs) == true)
        #expect(registry.match(ip, enabledSources: registry.allSourceIDs) == true)
    }
}
