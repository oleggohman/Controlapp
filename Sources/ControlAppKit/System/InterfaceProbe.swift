import Darwin
import Foundation

/// One IP address assigned to a network interface. `address` is in presentation form
/// ("192.168.1.2", "fe80::1"), without a zone suffix.
public struct InterfaceAddress: Hashable, Sendable {
    public var interface: String
    public var address: String

    public init(interface: String, address: String) {
        self.interface = interface
        self.address = address
    }
}

/// Lists the IP addresses of the Mac's active interfaces.
public protocol InterfaceProbe: Sendable {
    func interfaceAddresses() async -> [InterfaceAddress]
}

/// `InterfaceProbe` backed by `getifaddrs`: IPv4/IPv6 addresses of interfaces that are up,
/// excluding loopback. Thin adapter, not unit-tested.
public struct GetifaddrsInterfaceProbe: InterfaceProbe {
    public init() {}

    public func interfaceAddresses() async -> [InterfaceAddress] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return [] }
        defer { freeifaddrs(head) }

        var result: [InterfaceAddress] = []
        for entry in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let flags = Int32(entry.pointee.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0, let addr = entry.pointee.ifa_addr else { continue }

            var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
            let converted: Bool
            switch Int32(addr.pointee.sa_family) {
            case AF_INET:
                converted = addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { sin in
                    var raw = sin.pointee.sin_addr
                    return inet_ntop(AF_INET, &raw, &buffer, socklen_t(buffer.count)) != nil
                }
            case AF_INET6:
                converted = addr.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { sin6 in
                    var raw = sin6.pointee.sin6_addr
                    return inet_ntop(AF_INET6, &raw, &buffer, socklen_t(buffer.count)) != nil
                }
            default:
                continue
            }
            guard converted else { continue }
            let name = String(cString: entry.pointee.ifa_name)
            let address = buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
            result.append(InterfaceAddress(interface: name, address: address))
        }
        return result
    }
}
