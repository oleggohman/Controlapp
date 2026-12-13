import Foundation

/// What the menu-bar item shows.
public enum MenuBarDisplay: String, Codable, CaseIterable, Hashable, Sendable {
    case iconOnly
    case nameOnly
    case iconAndName
}

/// User preferences. Decoding tolerates missing keys by falling back to defaults.
public struct Settings: Codable, Hashable, Sendable {
    /// Allowed `minimumConfidence`; stored values outside it are clamped when decoding.
    public static let minimumConfidenceRange: ClosedRange<Double> = 0.5...1.0
    /// Allowed `updateInterval` in seconds; stored values outside it are clamped when decoding.
    public static let updateIntervalRange: ClosedRange<TimeInterval> = 1...300

    public var enableSwitching = true
    public var switchSmoothing = true
    public var minimumConfidence = 0.75
    public var useDefaultContext = false
    public var defaultContextID: UUID?
    public var allowMultipleActiveContexts = false
    public var restorePersistentContext = true
    /// Contexts active at last quit, restored at launch.
    public var persistentContextIDs: Set<UUID> = []
    /// Seconds between periodic evaluations.
    public var updateInterval: TimeInterval = 10
    public var menuBarDisplay: MenuBarDisplay = .iconAndName
    public var enabledSources: Set<SourceID> = []
    public var notificationsEnabled = true
    public var startAtLogin = false
    /// Show the verbose diagnostic trace in the event log. Stored so the choice survives relaunch.
    /// Encoding omits it while false to keep the 1.0.0 settings shape.
    public var detailedLog = false

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case enableSwitching, switchSmoothing, minimumConfidence, useDefaultContext, defaultContextID
        case allowMultipleActiveContexts, restorePersistentContext, persistentContextIDs, updateInterval
        case menuBarDisplay, enabledSources, notificationsEnabled, startAtLogin, detailedLog
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Settings()
        enableSwitching = try c.decodeIfPresent(Bool.self, forKey: .enableSwitching) ?? d.enableSwitching
        switchSmoothing = try c.decodeIfPresent(Bool.self, forKey: .switchSmoothing) ?? d.switchSmoothing
        let confidence = try c.decodeIfPresent(Double.self, forKey: .minimumConfidence) ?? d.minimumConfidence
        // A hand-edited value above 1 would silently stop all switching.
        let range = Self.minimumConfidenceRange
        minimumConfidence = min(max(confidence, range.lowerBound), range.upperBound)
        useDefaultContext = try c.decodeIfPresent(Bool.self, forKey: .useDefaultContext) ?? d.useDefaultContext
        defaultContextID = try c.decodeIfPresent(UUID.self, forKey: .defaultContextID)
        allowMultipleActiveContexts =
            try c.decodeIfPresent(Bool.self, forKey: .allowMultipleActiveContexts) ?? d.allowMultipleActiveContexts
        restorePersistentContext =
            try c.decodeIfPresent(Bool.self, forKey: .restorePersistentContext) ?? d.restorePersistentContext
        persistentContextIDs =
            try c.decodeIfPresent(Set<UUID>.self, forKey: .persistentContextIDs) ?? d.persistentContextIDs
        let interval = try c.decodeIfPresent(TimeInterval.self, forKey: .updateInterval) ?? d.updateInterval
        // A hand-edited 0 would evaluate non-stop; a huge value cannot be slept for.
        let intervalRange = Self.updateIntervalRange
        updateInterval = min(max(interval, intervalRange.lowerBound), intervalRange.upperBound)
        menuBarDisplay = try c.decodeIfPresent(MenuBarDisplay.self, forKey: .menuBarDisplay) ?? d.menuBarDisplay
        enabledSources = try c.decodeIfPresent(Set<SourceID>.self, forKey: .enabledSources) ?? d.enabledSources
        notificationsEnabled =
            try c.decodeIfPresent(Bool.self, forKey: .notificationsEnabled) ?? d.notificationsEnabled
        startAtLogin = try c.decodeIfPresent(Bool.self, forKey: .startAtLogin) ?? d.startAtLogin
        detailedLog = try c.decodeIfPresent(Bool.self, forKey: .detailedLog) ?? d.detailedLog
    }

    /// Writes the same shape as the 1.0.0 encoder. `detailedLog` is only written when it is on, so a
    /// default settings file stays byte-compatible with the old schema; 1.0.0's decoder ignores the
    /// extra key when the feature is enabled.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(enableSwitching, forKey: .enableSwitching)
        try c.encode(switchSmoothing, forKey: .switchSmoothing)
        try c.encode(minimumConfidence, forKey: .minimumConfidence)
        try c.encode(useDefaultContext, forKey: .useDefaultContext)
        try c.encodeIfPresent(defaultContextID, forKey: .defaultContextID)
        try c.encode(allowMultipleActiveContexts, forKey: .allowMultipleActiveContexts)
        try c.encode(restorePersistentContext, forKey: .restorePersistentContext)
        try c.encode(persistentContextIDs, forKey: .persistentContextIDs)
        try c.encode(updateInterval, forKey: .updateInterval)
        try c.encode(menuBarDisplay, forKey: .menuBarDisplay)
        try c.encode(enabledSources, forKey: .enabledSources)
        try c.encode(notificationsEnabled, forKey: .notificationsEnabled)
        try c.encode(startAtLogin, forKey: .startAtLogin)
        if detailedLog {
            try c.encode(true, forKey: .detailedLog)
        }
    }
}
