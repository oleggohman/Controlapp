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
    /// Display version of an update a background check found and the user has not looked at yet; nil otherwise.
    var pendingUpdateVersion: String? { get }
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
    public let pendingUpdateVersion: String? = nil
    public var onChange: (@MainActor () -> Void)?

    public init(automaticallyChecks: Bool = true, automaticallyDownloads: Bool = false, lastCheck: Date? = nil) {
        automaticallyChecksForUpdates = automaticallyChecks
        automaticallyDownloadsUpdates = automaticallyDownloads
        lastUpdateCheckDate = lastCheck
    }

    public func checkForUpdates() {}
}

/// Decides whether the real updater can run in this process.
public enum UpdaterConfiguration {
    /// False outside an app bundle (`swift run ControlApp`) or without a feed URL: the updater could not start
    /// there and would only show an error alert at every launch.
    public static func canStartUpdater(bundleIdentifier: String?, feedURL: String?) -> Bool {
        bundleIdentifier != nil && !(feedURL ?? "").isEmpty
    }

    /// Whether Sparkle's standard user driver may show the alert of an update found by a scheduled check.
    /// False when it proposes immediate focus (a check that ends right after the updater started, e.g. an
    /// overdue check at login): that would activate the app over whatever the user is doing. The app then
    /// only points at the update (menu item, notification) and the alert opens when the user asks for it.
    public static func standardDriverShowsScheduledUpdate(inImmediateFocus immediateFocus: Bool) -> Bool {
        !immediateFocus
    }
}

/// Marks the "ControlApp x.y.z is available" notification so a click on it can open the update.
public enum UpdateNotification {
    /// Category identifier carried by the notification.
    public static let category = "me.ohlz.ControlApp.update-available"
}
