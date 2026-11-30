import AppKit
import Foundation
import Network

/// A system event after which contexts are re-evaluated immediately instead of waiting for the timer.
public enum TriggerEvent: String, CaseIterable, Hashable, Sendable {
    case wake
    case networkChange
    case applicationLaunched
    case applicationTerminated
    case applicationActivated
    /// The set of processes capturing microphone input changed.
    case microphoneChange
}

/// Delivers `TriggerEvent`s to the coordinator. Injectable so tests can fire events directly.
@MainActor
public protocol TriggerSource: AnyObject {
    /// Starts observing; `handler` is called on the main actor for every event. Replaces an earlier handler.
    func start(_ handler: @escaping @MainActor (TriggerEvent) async -> Void)
    func stop()
}

/// Calls a handler every `interval` seconds. Injectable so tests can fire ticks directly.
@MainActor
public protocol RepeatingTimer: AnyObject {
    /// Starts (or restarts) the timer; the first call happens after one interval.
    func start(interval: TimeInterval, _ handler: @escaping @MainActor () async -> Void)
    func stop()
}

/// `TriggerSource` backed by NSWorkspace notifications (wake, app launch/terminate/activate),
/// `NWPathMonitor` (network changes) and `MicrophoneActivityObserver` (microphone capture changes).
/// Thin adapter, not unit-tested.
@MainActor
public final class SystemTriggerSource: TriggerSource {
    private var observers: [NSObjectProtocol] = []
    private var pathMonitor: NWPathMonitor?
    /// `NWPathMonitor` reports the current path right after starting; that is not a change.
    private var sawInitialPath = false
    private var microphoneObserver: MicrophoneActivityObserver?

    public init() {}

    public func start(_ handler: @escaping @MainActor (TriggerEvent) async -> Void) {
        stop()
        let center = NSWorkspace.shared.notificationCenter
        let events: [(Notification.Name, TriggerEvent)] = [
            (NSWorkspace.didWakeNotification, .wake),
            (NSWorkspace.didLaunchApplicationNotification, .applicationLaunched),
            (NSWorkspace.didTerminateApplicationNotification, .applicationTerminated),
            (NSWorkspace.didActivateApplicationNotification, .applicationActivated),
        ]
        for (name, event) in events {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated {
                    _ = Task { await handler(event) }
                }
            })
        }

        let monitor = NWPathMonitor()
        sawInitialPath = false
        monitor.pathUpdateHandler = { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                guard self.sawInitialPath else {
                    self.sawInitialPath = true
                    return
                }
                Task { await handler(.networkChange) }
            }
        }
        monitor.start(queue: .main)
        pathMonitor = monitor

        let microphone = MicrophoneActivityObserver {
            Task { await handler(.microphoneChange) }
        }
        microphone.start()
        microphoneObserver = microphone
    }

    public func stop() {
        let center = NSWorkspace.shared.notificationCenter
        for observer in observers {
            center.removeObserver(observer)
        }
        observers = []
        pathMonitor?.cancel()
        pathMonitor = nil
        microphoneObserver?.stop()
        microphoneObserver = nil
    }
}

/// `RepeatingTimer` backed by a sleeping main-actor task. Thin adapter, not unit-tested.
@MainActor
public final class TaskRepeatingTimer: RepeatingTimer {
    private var task: Task<Void, Never>?

    public init() {}

    public func start(interval: TimeInterval, _ handler: @escaping @MainActor () async -> Void) {
        stop()
        // Guard against zero/negative intervals spinning the main actor and against intervals too long
        // to sleep for (`Duration` traps on them).
        let range = Settings.updateIntervalRange
        let seconds = interval.isFinite ? min(max(range.lowerBound, interval), range.upperBound) : 10
        task = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(seconds))
                if Task.isCancelled { break }
                await handler()
            }
        }
    }

    public func stop() {
        task?.cancel()
        task = nil
    }
}
