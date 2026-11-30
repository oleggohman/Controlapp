import Foundation

/// Matches connected USB devices.
///
/// Rule type `usbDevice`, parameters `vendorID` (required) and `productID` (optional; empty or missing
/// = any product of the vendor). IDs are hex with a `0x` prefix ("0x05ac") or decimal ("1452").
@MainActor
public final class USBSource: EvidenceSource {
    public let id: SourceID = .usb
    public let name = "USB"
    public let ruleTypes: [RuleType] = [.usbDevice]

    private let probe: any USBProbe
    /// Devices from the last refresh; `nil` = not refreshed yet.
    private var devices: [USBDevice]?

    public init(probe: any USBProbe = IOKitUSBProbe()) {
        self.probe = probe
    }

    public var status: SourceStatus {
        devices == nil ? .noData : .ok
    }

    public func stop() {
        devices = nil
    }

    public func refresh() async {
        devices = await probe.usbDevices()
    }

    public func matches(_ rule: Rule) -> Bool? {
        // TODO(task 5): evaluate every object (ANY); today only the first object is used.
        guard rule.type == .usbDevice, let devices,
              let vendor = Self.parseID(rule.objects.first?["vendorID"])
        else { return nil }
        var product: Int?
        if HardwareRule.normalized(rule.objects.first?["productID"]) != nil {
            guard let parsed = Self.parseID(rule.objects.first?["productID"]) else { return nil }
            product = parsed
        }
        return devices.contains { $0.vendorID == vendor && (product == nil || $0.productID == product) }
    }

    public func suggestions() -> [RuleSuggestion] {
        let unique = HardwareRule.uniqueSorted(devices ?? [], key: { "\($0.vendorID):\($0.productID)" },
                                               name: \.name)
        return unique.map { device in
            let label = device.name.isEmpty ? "USB device \(Self.format(device.vendorID)):\(Self.format(device.productID))"
                                            : device.name
            return RuleSuggestion(type: .usbDevice,
                                  parameter: ["vendorID": Self.format(device.vendorID),
                                              "productID": Self.format(device.productID)],
                                  description: "\(label) is connected")
        }
    }

    /// "0x05ac" (hex) or "1452" (decimal) → 0...0xFFFF; `nil` when empty or invalid.
    static func parseID(_ text: String?) -> Int? {
        guard let text = HardwareRule.normalized(text) else { return nil }
        let value: Int?
        if text.hasPrefix("0x") {
            let digits = text.dropFirst(2)
            value = digits.isEmpty || !digits.allSatisfy(\.isHexDigit) ? nil : Int(digits, radix: 16)
        } else {
            value = text.allSatisfy({ $0.isASCII && $0.isNumber }) ? Int(text) : nil
        }
        guard let value, (0...0xFFFF).contains(value) else { return nil }
        return value
    }

    /// 16-bit ID as lowercase "0x%04x".
    static func format(_ id: Int) -> String {
        "0x" + String(format: "%04x", id)
    }
}
