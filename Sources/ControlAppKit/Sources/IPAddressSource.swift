import Darwin
import Foundation

/// An IPv4 or IPv6 network in CIDR form. A plain address is a full-length (/32 or /128) network.
public struct IPNetwork: Hashable, Sendable, CustomStringConvertible {
    /// Network address with host bits cleared: 4 bytes (IPv4) or 16 bytes (IPv6).
    public let bytes: [UInt8]
    public let prefixLength: Int

    /// Parses "address" or "address/prefix"; surrounding whitespace is ignored.
    public init?(_ text: String) {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 1 || parts.count == 2 else { return nil }
        guard let address = Self.parseAddress(String(parts[0])) else { return nil }
        var length = address.count * 8
        if parts.count == 2 {
            let digits = parts[1]
            guard !digits.isEmpty, digits.count <= 3, digits.allSatisfy({ $0.isASCII && $0.isNumber }),
                  let parsed = Int(digits)
            else { return nil }
            length = parsed
        }
        self.init(bytes: address, prefixLength: length)
    }

    /// Network of `address` with the given prefix length (e.g. to derive "192.168.1.0/24").
    public init?(address: String, prefixLength: Int) {
        guard let bytes = Self.parseAddress(address) else { return nil }
        self.init(bytes: bytes, prefixLength: prefixLength)
    }

    private init?(bytes: [UInt8], prefixLength: Int) {
        guard (0...bytes.count * 8).contains(prefixLength) else { return nil }
        self.bytes = Self.mask(bytes, prefixLength)
        self.prefixLength = prefixLength
    }

    /// Whether `address` (presentation form) lies in this network. Different families never match.
    public func contains(_ address: String) -> Bool {
        guard let other = Self.parseAddress(address), other.count == bytes.count else { return false }
        return Self.mask(other, prefixLength) == bytes
    }

    public var isIPv4: Bool { bytes.count == 4 }

    public var description: String {
        var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        let family = isIPv4 ? AF_INET : AF_INET6
        let converted = bytes.withUnsafeBytes { raw in
            inet_ntop(family, raw.baseAddress, &buffer, socklen_t(buffer.count)) != nil
        }
        guard converted else { return "?" }
        return buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) } + "/\(prefixLength)"
    }

    /// Presentation-form address → 4 or 16 bytes, or `nil` if invalid.
    static func parseAddress(_ text: String) -> [UInt8]? {
        if text.contains(":") {
            var raw = in6_addr()
            guard inet_pton(AF_INET6, text, &raw) == 1 else { return nil }
            return withUnsafeBytes(of: &raw) { Array($0) }
        }
        var raw = in_addr()
        guard inet_pton(AF_INET, text, &raw) == 1 else { return nil }
        return withUnsafeBytes(of: &raw) { Array($0) }
    }

    private static func mask(_ bytes: [UInt8], _ prefixLength: Int) -> [UInt8] {
        bytes.enumerated().map { index, byte in
            let bits = min(8, max(0, prefixLength - index * 8))
            return bits == 0 ? 0 : byte & UInt8(truncatingIfNeeded: 0xFF << (8 - bits))
        }
    }
}

/// Matches when any interface has an address inside the rule's network.
///
/// Parameters: `network` = CIDR ("192.168.1.0/24", "fd00::/64") or a single address (exact match).
@MainActor
public final class IPAddressSource: EvidenceSource {
    public let id: SourceID = .ipAddress
    public let name = "IP Address"
    public let ruleTypes: [RuleType] = [.ipAddress]

    private let probe: any InterfaceProbe
    /// Addresses from the last refresh; `nil` = not refreshed yet.
    private var addresses: [InterfaceAddress]?

    public init(probe: any InterfaceProbe = GetifaddrsInterfaceProbe()) {
        self.probe = probe
    }

    public var status: SourceStatus {
        addresses == nil ? .noData : .ok
    }

    public func stop() {
        addresses = nil
    }

    public func refresh() async {
        addresses = await probe.interfaceAddresses()
    }

    public func matches(_ rule: Rule) -> Bool? {
        // TODO(task 5): evaluate every object (ANY); today only the first object is used.
        guard let addresses, let text = rule.objects.first?["network"], let network = IPNetwork(text)
        else { return nil }
        return addresses.contains { network.contains($0.address) }
    }

    /// One suggestion per local network: /24 for IPv4, /64 for IPv6. Link-local addresses are skipped.
    public func suggestions() -> [RuleSuggestion] {
        var networks: [IPNetwork] = []
        var interfaces: [String] = []
        for entry in addresses ?? [] {
            guard let bytes = IPNetwork.parseAddress(entry.address), !Self.isLinkLocal(bytes),
                  let network = IPNetwork(address: entry.address, prefixLength: bytes.count == 4 ? 24 : 64),
                  !networks.contains(network)
            else { continue }
            networks.append(network)
            interfaces.append(entry.interface)
        }
        return zip(networks, interfaces).map { network, interface in
            RuleSuggestion(type: .ipAddress, parameter: ["network": network.description],
                           description: "IP address in \(network) (\(interface))")
        }
    }

    /// 169.254.0.0/16 or fe80::/10.
    private static func isLinkLocal(_ bytes: [UInt8]) -> Bool {
        bytes.count == 4 ? bytes[0] == 169 && bytes[1] == 254 : bytes[0] == 0xFE && bytes[1] & 0xC0 == 0x80
    }
}
