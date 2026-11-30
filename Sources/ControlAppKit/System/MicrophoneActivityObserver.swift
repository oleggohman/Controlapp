import CoreAudio
import Foundation

/// Watches CoreAudio process objects and calls `onChange` when the set of processes capturing microphone input
/// changes. The HAL is reached through `MicrophoneHAL`, which tests replace with a fake.
///
/// - The system-object listener on `kAudioHardwarePropertyProcessObjectList` only re-attaches per-process
///   listeners; the list changes on any audio playback, so it does not fire by itself.
/// - Each process object gets a listener on `kAudioProcessPropertyIsRunningInput`.
/// - After any callback the capturing set is recomputed; `onChange` fires only when it differs from the previous
///   one. The set computed in `start()` is the baseline and does not fire.
/// - When the audio service restarts (`kAudioHardwarePropertyServiceRestarted`) the HAL has dropped every
///   listener and the process objects are new: all listeners are re-established, the baseline is retaken and
///   `onChange` fires once, since changes may have been missed.
@MainActor
final class MicrophoneActivityObserver {
    private let hal: any MicrophoneHAL
    private let onChange: @MainActor () -> Void
    /// Tokens of the listeners on the system object.
    private var systemTokens: [AudioListenerToken] = []
    private var processTokens: [AudioObjectID: AudioListenerToken] = [:]
    private var capturing: Set<AudioObjectID> = []

    init(hal: (any MicrophoneHAL)? = nil, onChange: @escaping @MainActor () -> Void) {
        self.hal = hal ?? CoreAudioMicrophoneHAL()
        self.onChange = onChange
    }

    /// Process objects to attach to and detach from when the process list goes from `old` to `new`.
    nonisolated static func diff(old: Set<AudioObjectID>, new: Set<AudioObjectID>)
        -> (added: Set<AudioObjectID>, removed: Set<AudioObjectID>) {
        (added: new.subtracting(old), removed: old.subtracting(new))
    }

    func start() {
        stop()
        attachAll()
    }

    func stop() {
        detachAll()
        capturing = []
    }

    private func attachAll() {
        let system = AudioObjectID(kAudioObjectSystemObject)
        let listeners: [(AudioObjectPropertySelector, @MainActor (MicrophoneActivityObserver) -> Void)] = [
            (kAudioHardwarePropertyProcessObjectList, { $0.processListChanged() }),
            (kAudioHardwarePropertyServiceRestarted, { $0.serviceRestarted() }),
        ]
        for (selector, action) in listeners {
            let token = hal.addListener(object: system, selector: selector) { [weak self] in
                guard let self else { return }
                action(self)
            }
            if let token {
                systemTokens.append(token)
            }
        }
        syncProcessListeners()
        // Baseline: whatever is capturing right now is not a change.
        capturing = currentCapturing()
    }

    private func detachAll() {
        for token in systemTokens {
            hal.removeListener(token)
        }
        systemTokens = []
        for process in Array(processTokens.keys) {
            detach(process)
        }
    }

    /// The HAL dropped its listeners; removing the stale ones first is best-effort and keeps it from ever
    /// holding two sets.
    private func serviceRestarted() {
        detachAll()
        attachAll()
        onChange()
    }

    private func processListChanged() {
        syncProcessListeners()
        recomputeAndFire()
    }

    private func inputStateChanged() {
        recomputeAndFire()
    }

    /// Attaches listeners to new process objects and drops those of vanished ones.
    /// A failed HAL query keeps the current listeners.
    private func syncProcessListeners() {
        guard let processes = hal.processObjects() else { return }
        let change = Self.diff(old: Set(processTokens.keys), new: Set(processes))
        for process in change.removed {
            detach(process)
        }
        for process in change.added {
            attach(process)
        }
    }

    private func attach(_ process: AudioObjectID) {
        processTokens[process] = hal.addListener(object: process, selector: kAudioProcessPropertyIsRunningInput) {
            [weak self] in self?.inputStateChanged()
        }
    }

    private func detach(_ process: AudioObjectID) {
        guard let token = processTokens.removeValue(forKey: process) else { return }
        hal.removeListener(token)
    }

    /// Process objects (among those with a listener) currently capturing input.
    private func currentCapturing() -> Set<AudioObjectID> {
        Set(processTokens.keys.filter { hal.isRunningInput($0) })
    }

    private func recomputeAndFire() {
        let now = currentCapturing()
        guard now != capturing else { return }
        capturing = now
        onChange()
    }
}
