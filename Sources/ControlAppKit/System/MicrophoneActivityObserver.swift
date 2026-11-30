import CoreAudio
import Foundation

/// Watches CoreAudio process objects and calls `onChange` when the set of processes capturing microphone input
/// changes. Thin adapter around HAL property listeners, not unit-tested (only `diff` is).
///
/// - The system-object listener on `kAudioHardwarePropertyProcessObjectList` only re-attaches per-process
///   listeners; the list changes on any audio playback, so it does not fire by itself.
/// - Each process object gets a listener on `kAudioProcessPropertyIsRunningInput`.
/// - After any callback the capturing set is recomputed; `onChange` fires only when it differs from the previous
///   one. The set computed in `start()` is the baseline and does not fire.
@MainActor
final class MicrophoneActivityObserver {
    private let onChange: @MainActor () -> Void
    /// Listener blocks must be removed with the same block instance and queue they were added with.
    private var systemBlock: AudioObjectPropertyListenerBlock?
    private var processBlocks: [AudioObjectID: AudioObjectPropertyListenerBlock] = [:]
    private var capturing: Set<AudioObjectID> = []
    private let queue = DispatchQueue.main

    init(onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
    }

    /// Process objects to attach to and detach from when the process list goes from `old` to `new`.
    nonisolated static func diff(old: Set<AudioObjectID>, new: Set<AudioObjectID>)
        -> (added: Set<AudioObjectID>, removed: Set<AudioObjectID>) {
        (added: new.subtracting(old), removed: old.subtracting(new))
    }

    func start() {
        stop()
        var address = CoreAudioProcessProbe.address(kAudioHardwarePropertyProcessObjectList)
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.processListChanged() }
        }
        if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue, block)
            == noErr {
            systemBlock = block
        }
        syncProcessListeners()
        // Baseline: whatever is capturing right now is not a change.
        capturing = currentCapturing()
    }

    func stop() {
        if let systemBlock {
            var address = CoreAudioProcessProbe.address(kAudioHardwarePropertyProcessObjectList)
            _ = AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue,
                                                       systemBlock)
        }
        systemBlock = nil
        for process in Array(processBlocks.keys) {
            detach(process)
        }
        capturing = []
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
        guard let processes = CoreAudioProcessProbe.processObjects() else { return }
        let change = Self.diff(old: Set(processBlocks.keys), new: Set(processes))
        for process in change.removed {
            detach(process)
        }
        for process in change.added {
            attach(process)
        }
    }

    private func attach(_ process: AudioObjectID) {
        var address = CoreAudioProcessProbe.address(kAudioProcessPropertyIsRunningInput)
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.inputStateChanged() }
        }
        if AudioObjectAddPropertyListenerBlock(process, &address, queue, block) == noErr {
            processBlocks[process] = block
        }
    }

    private func detach(_ process: AudioObjectID) {
        guard let block = processBlocks.removeValue(forKey: process) else { return }
        var address = CoreAudioProcessProbe.address(kAudioProcessPropertyIsRunningInput)
        // Fails for process objects that are already gone; nothing left to remove then.
        _ = AudioObjectRemovePropertyListenerBlock(process, &address, queue, block)
    }

    /// Process objects (among those with a listener) currently capturing input.
    private func currentCapturing() -> Set<AudioObjectID> {
        Set(processBlocks.keys.filter { CoreAudioProcessProbe.isRunningInput($0) })
    }

    private func recomputeAndFire() {
        let now = currentCapturing()
        guard now != capturing else { return }
        capturing = now
        onChange()
    }
}
