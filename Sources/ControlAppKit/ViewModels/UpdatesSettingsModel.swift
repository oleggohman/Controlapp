import Foundation
import Observation

/// Backs the Updates card of the General pane: mirrors the updater's state and writes the user's changes back.
@MainActor
@Observable
public final class UpdatesSettingsModel {
    public private(set) var canCheckForUpdates = false
    /// Version of the update found in the background that still waits for the user's attention; nil otherwise.
    public private(set) var pendingUpdateVersion: String?
    /// Called once each time a background check finds an update, with its version.
    @ObservationIgnored public var onUpdateAvailable: (@MainActor (String) -> Void)?
    private var checksAutomatically = false
    private var downloadsAutomatically = false
    private var lastCheckDate: Date?

    @ObservationIgnored private let controller: any UpdateController
    @ObservationIgnored private let dateFormatter: DateFormatter

    /// The default time zone follows the system setting, also when it changes while the app runs.
    public init(controller: any UpdateController, timeZone: TimeZone = .autoupdatingCurrent) {
        self.controller = controller
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "MMM d, yyyy 'at' HH:mm"
        dateFormatter = formatter
        refresh()
        controller.onChange = { [weak self] in self?.refresh() }
    }

    public var automaticallyChecksForUpdates: Bool {
        get { checksAutomatically }
        set {
            controller.automaticallyChecksForUpdates = newValue
            refresh()
        }
    }

    /// Writes are ignored while automatic checks are off (the switch is disabled then).
    public var automaticallyDownloadsUpdates: Bool {
        get { downloadsAutomatically }
        set {
            guard canChangeAutomaticDownloads else { return }
            controller.automaticallyDownloadsUpdates = newValue
            refresh()
        }
    }

    /// Installing automatically only makes sense while the updater checks on its own.
    public var canChangeAutomaticDownloads: Bool { checksAutomatically }

    /// "Last checked: never" or "Last checked: Jan 15, 2027 at 08:00".
    public var lastCheckText: String {
        guard let lastCheckDate else { return "Last checked: never" }
        return "Last checked: \(dateFormatter.string(from: lastCheckDate))"
    }

    /// Check Now; does nothing while a check is not possible.
    public func checkForUpdates() {
        guard controller.canCheckForUpdates else { return }
        controller.checkForUpdates()
    }

    /// The user clicked a notification of `category`: the update notification opens the update (the same as
    /// Check Now, which brings the waiting alert forward); any other notification does nothing here.
    public func handleNotificationClick(category: String) {
        guard category == UpdateNotification.category else { return }
        checkForUpdates()
    }

    /// Re-reads every value from the updater.
    public func refresh() {
        canCheckForUpdates = controller.canCheckForUpdates
        checksAutomatically = controller.automaticallyChecksForUpdates
        downloadsAutomatically = controller.automaticallyDownloadsUpdates
        lastCheckDate = controller.lastUpdateCheckDate
        let pending = controller.pendingUpdateVersion
        guard pending != pendingUpdateVersion else { return }
        pendingUpdateVersion = pending
        if let pending {
            onUpdateAvailable?(pending)
        }
    }
}
