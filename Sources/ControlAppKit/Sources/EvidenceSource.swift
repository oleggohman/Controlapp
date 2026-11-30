import Foundation

/// Health of an evidence source.
public enum SourceStatus: Hashable, Sendable {
    /// Data is available; rules are evaluated.
    case ok
    /// No data yet (or the hardware/service is absent); rules are ignored.
    case noData
    /// The user has not granted a required permission; rules are ignored. Carries a human-readable reason.
    case unauthorized(String)
}

/// A ready-made rule object the UI can offer when the user edits a rule; applying it adds one row.
public struct RuleSuggestion: Hashable, Sendable {
    public var type: RuleType
    /// One rule object (app objects carry `bundleID` and the display `name`).
    public var object: [String: String]
    public var description: String

    public init(type: RuleType, object: [String: String], description: String) {
        self.type = type
        self.object = object
        self.description = description
    }
}

/// Something that observes the environment and decides whether rules match.
///
/// Sources are main-actor objects owned by the coordinator. Slow work (processes, network) happens in
/// `refresh()`, which awaits off-main helpers; `matches(object:type:)` only reads cached state and must be cheap.
/// A source answers for ONE object of a rule; `SourceRegistry.match` combines the objects (ANY).
@MainActor
public protocol EvidenceSource: AnyObject {
    var id: SourceID { get }
    /// Display name.
    var name: String { get }
    /// Rule types this source evaluates.
    var ruleTypes: [RuleType] { get }
    var status: SourceStatus { get }

    /// Begin observing (notifications, permission requests). Default: no-op.
    func start()
    /// Stop observing and release resources. Default: no-op.
    func stop()
    /// Re-read the environment. Default: no-op.
    func refresh() async
    /// Rule set changed; sources that probe per rule (scripts, hosts) update what they track. Default: no-op.
    func rulesDidChange(_ rules: [Rule])
    /// Evaluates one object of a rule of `type` (before `negate`). `nil` when the object cannot be evaluated:
    /// no data yet, a type the source does not handle, or bad parameters.
    func matches(object: [String: String], type: RuleType) -> Bool?
    /// Rules the user may want to add based on what the source currently sees. Default: none.
    func suggestions() -> [RuleSuggestion]
}

public extension EvidenceSource {
    func start() {}
    func stop() {}
    func refresh() async {}
    func rulesDidChange(_ rules: [Rule]) {}
    func suggestions() -> [RuleSuggestion] { [] }
}

// Identifiers of the built-in sources and rule types.
public extension SourceID {
    static let timeOfDay: SourceID = "timeOfDay"
    static let contextEvidence: SourceID = "contextEvidence"
    static let shellScript: SourceID = "shellScript"
    static let hostAvailability: SourceID = "hostAvailability"
    static let wifi: SourceID = "wifi"
    static let ipAddress: SourceID = "ipAddress"
    static let runningApplication: SourceID = "runningApplication"
    static let activeApplication: SourceID = "activeApplication"
    static let power: SourceID = "power"
    static let monitor: SourceID = "monitor"
    static let mountedVolume: SourceID = "mountedVolume"
    static let usb: SourceID = "usb"
    static let audioOutput: SourceID = "audioOutput"
    static let microphone: SourceID = "microphone"
}

// The "Parameters" below are the keys of each object in `Rule.objects`.
public extension RuleType {
    /// Parameters: `day` (any|weekday|weekend|monday…sunday), `start`, `end` ("HH:mm").
    static let timeOfDay: RuleType = "timeOfDay"
    /// Parameters: `context` (UUID string of the context that must be active).
    static let contextActive: RuleType = "contextActive"
    /// Parameters: `command` (run with `/bin/sh -c`; exit 0 = match).
    static let shellScript: RuleType = "shellScript"
    /// Parameters: `host` (name or address; reachable = match).
    static let hostAvailability: RuleType = "hostAvailability"
    /// Parameters: `ssid` (exact name of the connected Wi-Fi network).
    static let wifiSSID: RuleType = "wifiSSID"
    /// Parameters: `bssid` (MAC of the connected access point, case-insensitive).
    static let wifiBSSID: RuleType = "wifiBSSID"
    /// Parameters: `network` (CIDR such as "192.168.1.0/24" or "fd00::/64", or a single address).
    static let ipAddress: RuleType = "ipAddress"
    /// Parameters: `bundleID` (application bundle identifier, case-insensitive; running = match).
    static let runningApplication: RuleType = "runningApplication"
    /// Parameters: `bundleID` (application bundle identifier, case-insensitive; frontmost = match).
    static let activeApplication: RuleType = "activeApplication"
    /// Parameters: `source` ("ac" | "battery").
    static let power: RuleType = "power"
    /// Parameters: `name` (display name, case-insensitive) and/or `id` ("vendor:model:serial").
    static let monitor: RuleType = "monitor"
    /// Parameters: `name` (volume name, case-insensitive; mounted = match).
    static let mountedVolume: RuleType = "mountedVolume"
    /// Parameters: `vendorID`, optional `productID` ("0x05ac" hex or decimal; connected = match).
    static let usbDevice: RuleType = "usbDevice"
    /// Parameters: `name` (device name, case-insensitive; default output = match).
    static let audioOutput: RuleType = "audioOutput"
    /// Per object: `bundleID` (application bundle identifier, case-insensitive), optional `name`; match when any
    /// of the apps, or one of its helper processes `<id>.*`, is capturing microphone input.
    static let microphoneInUse: RuleType = "microphoneInUse"
}
