import Foundation

/// The app's software updater. Injectable so the Updates settings can be tested and previewed without Sparkle.
@MainActor
public protocol UpdateController: AnyObject {
    /// Whether the updater checks for updates in the background on its schedule.
    var automaticallyChecksForUpdates: Bool { get set }
    /// Whether found updates are downloaded and installed without asking.
    var automaticallyDownloadsUpdates: Bool { get set }
    /// False while a check or an update session is already in progress.
    var canCheckForUpdates: Bool { get }
    /// When the last check finished; nil before the first one.
    var lastUpdateCheckDate: Date? { get }
    /// Called on the main actor whenever the updater changes one of the values above on its own.
    var onChange: (@MainActor () -> Void)? { get set }
    /// Starts a user-initiated check that shows its progress and result.
    func checkForUpdates()
}

/// `UpdateController` that never checks: keeps the toggles in memory. For previews, snapshots and tests.
@MainActor
public final class NoUpdateController: UpdateController {
    public var automaticallyChecksForUpdates: Bool
    public var automaticallyDownloadsUpdates: Bool
    public let canCheckForUpdates = false
    public let lastUpdateCheckDate: Date?
    public var onChange: (@MainActor () -> Void)?

    public init(automaticallyChecks: Bool = true, automaticallyDownloads: Bool = false, lastCheck: Date? = nil) {
        automaticallyChecksForUpdates = automaticallyChecks
        automaticallyDownloadsUpdates = automaticallyDownloads
        lastUpdateCheckDate = lastCheck
    }

    public func checkForUpdates() {}
}
