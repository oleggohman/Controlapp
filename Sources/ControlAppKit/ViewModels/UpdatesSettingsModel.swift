import Foundation
import Observation

/// Backs the Updates card of the General pane: mirrors the updater's state and writes the user's changes back.
@MainActor
@Observable
public final class UpdatesSettingsModel {
    public private(set) var canCheckForUpdates = false
    private var checksAutomatically = false
    private var downloadsAutomatically = false
    private var lastCheckDate: Date?

    @ObservationIgnored private let controller: any UpdateController
    @ObservationIgnored private let dateFormatter: DateFormatter

    public init(controller: any UpdateController, timeZone: TimeZone = .current) {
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

    /// Re-reads every value from the updater.
    public func refresh() {
        canCheckForUpdates = controller.canCheckForUpdates
        checksAutomatically = controller.automaticallyChecksForUpdates
        downloadsAutomatically = controller.automaticallyDownloadsUpdates
        lastCheckDate = controller.lastUpdateCheckDate
    }
}
