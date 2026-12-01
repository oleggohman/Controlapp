import Foundation
import Observation

/// A context offered by a context picker.
public struct ContextOption: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    /// 0 for roots.
    public var depth: Int
    /// Ancestor path, e.g. "Work › Office".
    public var title: String
    public var iconColor: CAColorToken

    public init(id: UUID, name: String, depth: Int, title: String, iconColor: CAColorToken) {
        self.id = id
        self.name = name
        self.depth = depth
        self.title = title
        self.iconColor = iconColor
    }

    /// Every context of `tree` in pre-order (parents before their children, siblings in stored order).
    public static func options(for tree: ContextTree) -> [ContextOption] {
        tree.roots.flatMap { tree.subtree(of: $0.id) }.compactMap { id in
            guard let item = tree.context(id) else { return nil }
            let path = tree.ancestors(of: id).reversed().compactMap { tree.context($0)?.name } + [item.name]
            return ContextOption(id: id, name: item.name, depth: path.count - 1, title: path.joined(separator: " › "),
                                 iconColor: item.iconColor)
        }
    }
}

/// Backs the General pane: reads the coordinator's settings and writes validated changes back.
@MainActor
@Observable
public final class GeneralSettingsModel: PendingEditsCommitting {
    /// Allowed minimum confidence for switching.
    public static let thresholdRange: ClosedRange<Double> = Settings.minimumConfidenceRange
    /// Allowed seconds between periodic evaluations.
    public static let intervalRange: ClosedRange<TimeInterval> = Settings.updateIntervalRange

    /// Why the last start-at-login change failed; nil after a success.
    public private(set) var loginItemError: String?

    @ObservationIgnored public let coordinator: ControlAppCoordinator
    @ObservationIgnored private let loginItems: any LoginItemService
    @ObservationIgnored private let intervalCommitDelay: Duration
    @ObservationIgnored private var intervalCommit: Task<Void, Never>?
    /// Interval chosen in the UI but not saved yet.
    private var stagedUpdateInterval: TimeInterval?

    /// `intervalCommitDelay` is how long `stageUpdateInterval` waits for further changes before saving.
    public init(
        coordinator: ControlAppCoordinator, loginItems: any LoginItemService,
        intervalCommitDelay: Duration = .milliseconds(300)
    ) {
        self.coordinator = coordinator
        self.loginItems = loginItems
        self.intervalCommitDelay = intervalCommitDelay
        coordinator.registerPendingEdits(self)
    }

    private var settings: Settings { coordinator.settings }

    // MARK: Switching

    public var enableSwitching: Bool {
        get { settings.enableSwitching }
        set { coordinator.setSwitchingEnabled(newValue) }
    }

    public var switchSmoothing: Bool {
        get { settings.switchSmoothing }
        set { update { $0.switchSmoothing = newValue } }
    }

    /// Clamped to `thresholdRange`, also when reading an out-of-range stored value.
    public var minimumConfidence: Double {
        get { Self.clamp(settings.minimumConfidence, to: Self.thresholdRange) }
        set { update { $0.minimumConfidence = Self.clamp(newValue, to: Self.thresholdRange) } }
    }

    /// Seconds, clamped to `intervalRange`.
    public var updateInterval: TimeInterval {
        get { Self.clamp(settings.updateInterval, to: Self.intervalRange) }
        set { update { $0.updateInterval = Self.clamp(newValue, to: Self.intervalRange) } }
    }

    /// The interval to show: the staged value while one is waiting to be saved.
    public var displayedUpdateInterval: TimeInterval {
        stagedUpdateInterval ?? updateInterval
    }

    /// Takes a new interval from a control that changes in quick steps (a held stepper) and saves it once
    /// no further change has arrived for the commit delay, instead of rewriting the configuration and
    /// restarting the timer at every step.
    public func stageUpdateInterval(_ value: TimeInterval) {
        stagedUpdateInterval = Self.clamp(value, to: Self.intervalRange)
        intervalCommit?.cancel()
        // Holds the model until the delay is over, so the staged value is saved even when the window that
        // owns the model closes first.
        intervalCommit = Task { [intervalCommitDelay] in
            try? await Task.sleep(for: intervalCommitDelay)
            guard !Task.isCancelled else { return }
            commitStagedUpdateInterval()
        }
    }

    /// Saves the staged interval now; does nothing when none is staged.
    public func commitStagedUpdateInterval() {
        intervalCommit?.cancel()
        intervalCommit = nil
        guard let staged = stagedUpdateInterval else { return }
        stagedUpdateInterval = nil
        updateInterval = staged
    }

    /// Quitting while an interval is still staged (within its commit delay) must not drop it.
    public func commitPendingEdits() {
        commitStagedUpdateInterval()
    }

    // MARK: Default context

    public var defaultContextOptions: [ContextOption] {
        ContextOption.options(for: coordinator.tree)
    }

    /// Turning this on without a chosen default selects the first context.
    public var useDefaultContext: Bool {
        get { settings.useDefaultContext }
        set {
            update { settings in
                settings.useDefaultContext = newValue
                if newValue, settings.defaultContextID == nil {
                    settings.defaultContextID = defaultContextOptions.first?.id
                }
            }
        }
    }

    /// IDs that are not in the tree are ignored.
    public var defaultContextID: UUID? {
        get { settings.defaultContextID }
        set {
            if let newValue, !coordinator.tree.contains(newValue) { return }
            update { $0.defaultContextID = newValue }
        }
    }

    public var restorePersistentContext: Bool {
        get { settings.restorePersistentContext }
        set { update { $0.restorePersistentContext = newValue } }
    }

    // MARK: App

    public var notificationsEnabled: Bool {
        get { settings.notificationsEnabled }
        set { update { $0.notificationsEnabled = newValue } }
    }

    public var menuBarDisplay: MenuBarDisplay {
        get { settings.menuBarDisplay }
        set { update { $0.menuBarDisplay = newValue } }
    }

    public static func title(for display: MenuBarDisplay) -> String {
        switch display {
        case .iconOnly: "Icon only"
        case .nameOnly: "Name only"
        case .iconAndName: "Icon and name"
        }
    }

    /// Registers or unregisters the login item first; the setting changes only when that succeeds,
    /// otherwise `loginItemError` explains why.
    public var startAtLogin: Bool {
        get { settings.startAtLogin }
        set {
            do {
                try loginItems.setEnabled(newValue)
                loginItemError = nil
                update { $0.startAtLogin = newValue }
            } catch {
                loginItemError = error.localizedDescription
            }
        }
    }

    /// Adopts the system's login item state (the user may have changed it in System Settings).
    public func refreshLoginItemStatus() {
        let enabled = loginItems.isEnabled
        update { $0.startAtLogin = enabled }
    }

    // MARK: Internals

    private func update(_ change: (inout Settings) -> Void) {
        var newSettings = settings
        change(&newSettings)
        guard newSettings != settings else { return }
        coordinator.updateSettings(newSettings)
    }

    /// Non-finite values fall back to the lower bound.
    private static func clamp(_ value: Double, to range: ClosedRange<Double>) -> Double {
        guard value.isFinite else { return range.lowerBound }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}
