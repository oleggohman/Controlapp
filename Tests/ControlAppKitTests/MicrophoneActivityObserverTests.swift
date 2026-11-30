import CoreAudio
import Foundation
import Testing
@testable import ControlAppKit

@Suite struct MicrophoneActivityObserverDiffTests {
    @Test func reportsAddedAndRemovedObjects() {
        let diff = MicrophoneActivityObserver.diff(old: [1, 2, 3], new: [2, 3, 4, 5])
        #expect(diff.added == [4, 5])
        #expect(diff.removed == [1])
    }

    @Test func identicalSetsGiveEmptyDiff() {
        let diff = MicrophoneActivityObserver.diff(old: [7, 8], new: [8, 7])
        #expect(diff.added.isEmpty)
        #expect(diff.removed.isEmpty)
    }

    @Test func fromEmptyAddsEverything() {
        let diff = MicrophoneActivityObserver.diff(old: [], new: [1, 2])
        #expect(diff.added == [1, 2])
        #expect(diff.removed.isEmpty)
    }

    @Test func toEmptyRemovesEverything() {
        let diff = MicrophoneActivityObserver.diff(old: [1, 2], new: [])
        #expect(diff.added.isEmpty)
        #expect(diff.removed == [1, 2])
    }
}

/// In-memory `MicrophoneHAL`: tests set the process list and the capturing processes, then fire listeners.
@MainActor
final class FakeMicrophoneHAL: MicrophoneHAL {
    struct Listener: Equatable {
        var object: AudioObjectID
        var selector: AudioObjectPropertySelector
    }

    static let system = AudioObjectID(kAudioObjectSystemObject)

    /// `nil` makes the process-list query fail.
    var processes: [AudioObjectID]? = []
    var running: Set<AudioObjectID> = []
    /// Objects for which adding a listener fails.
    var failingObjects: Set<AudioObjectID> = []
    private(set) var addCount = 0
    private(set) var removed: [AudioListenerToken] = []
    private var nextToken: UInt = 1
    private var handlers: [AudioListenerToken: (listener: Listener, handler: @MainActor () -> Void)] = [:]

    /// Listeners currently installed.
    var listeners: [Listener] { handlers.values.map(\.listener) }

    func listenerCount(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> Int {
        listeners.filter { $0 == Listener(object: object, selector: selector) }.count
    }

    /// Objects with an input-state listener.
    var observedProcesses: Set<AudioObjectID> {
        Set(listeners.filter { $0.selector == kAudioProcessPropertyIsRunningInput }.map(\.object))
    }

    func processObjects() -> [AudioObjectID]? { processes }
    func isRunningInput(_ process: AudioObjectID) -> Bool { running.contains(process) }

    func addListener(object: AudioObjectID, selector: AudioObjectPropertySelector,
                     handler: @escaping @MainActor () -> Void) -> AudioListenerToken? {
        guard !failingObjects.contains(object) else { return nil }
        addCount += 1
        let token = AudioListenerToken(rawValue: nextToken)
        nextToken += 1
        handlers[token] = (Listener(object: object, selector: selector), handler)
        return token
    }

    func removeListener(_ token: AudioListenerToken) {
        removed.append(token)
        handlers[token] = nil
    }

    /// Calls every installed listener for `selector` on `object`, like the HAL does on a property change.
    func fire(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) {
        for entry in handlers.values where entry.listener == Listener(object: object, selector: selector) {
            entry.handler()
        }
    }

    /// Simulates a coreaudiod restart: every listener is gone without having been removed.
    func dropAllListeners() -> [@MainActor () -> Void] {
        let restart = handlers.values
            .filter { $0.listener.selector == kAudioHardwarePropertyServiceRestarted }
            .map(\.handler)
        handlers = [:]
        return restart
    }
}

@MainActor
@Suite("Microphone activity observer")
struct MicrophoneActivityObserverTests {
    private let system = FakeMicrophoneHAL.system
    private let processList = kAudioHardwarePropertyProcessObjectList
    private let input = kAudioProcessPropertyIsRunningInput
    private let restarted = kAudioHardwarePropertyServiceRestarted

    private final class Counter {
        var value = 0
    }

    private func makeObserver(_ hal: FakeMicrophoneHAL) -> (MicrophoneActivityObserver, Counter) {
        let counter = Counter()
        return (MicrophoneActivityObserver(hal: hal) { counter.value += 1 }, counter)
    }

    @Test("start listens to the process list, the service restart and every process")
    func startAttaches() {
        let hal = FakeMicrophoneHAL()
        hal.processes = [10, 11]
        let (observer, _) = makeObserver(hal)
        observer.start()
        #expect(hal.listenerCount(system, processList) == 1)
        #expect(hal.listenerCount(system, restarted) == 1)
        #expect(hal.observedProcesses == [10, 11])
        #expect(hal.listeners.count == 4)
    }

    @Test("a process already capturing at start is the baseline and does not fire")
    func baselineDoesNotFire() {
        let hal = FakeMicrophoneHAL()
        hal.processes = [10, 11]
        hal.running = [10]
        let (observer, fired) = makeObserver(hal)
        observer.start()
        #expect(fired.value == 0)
        hal.fire(10, input)
        hal.fire(system, processList)
        #expect(fired.value == 0)
    }

    @Test("fires once per change of the capturing set, not per callback")
    func firesOnSetChange() {
        let hal = FakeMicrophoneHAL()
        hal.processes = [10, 11]
        let (observer, fired) = makeObserver(hal)
        observer.start()

        hal.running = [10]
        hal.fire(10, input)
        #expect(fired.value == 1)
        hal.fire(10, input)
        hal.fire(11, input)
        #expect(fired.value == 1)

        hal.running = [10, 11]
        hal.fire(11, input)
        #expect(fired.value == 2)

        hal.running = []
        hal.fire(10, input)
        #expect(fired.value == 3)
    }

    @Test("a process-list change re-attaches listeners and does not fire by itself")
    func listChangeReattaches() {
        let hal = FakeMicrophoneHAL()
        hal.processes = [10, 11]
        let (observer, fired) = makeObserver(hal)
        observer.start()

        hal.processes = [11, 12]
        hal.fire(system, processList)
        #expect(hal.observedProcesses == [11, 12])
        #expect(hal.removed.count == 1)
        #expect(fired.value == 0)

        hal.running = [12]
        hal.fire(12, input)
        #expect(fired.value == 1)
    }

    @Test("a capturing process that appears or vanishes with a list change fires")
    func listChangeWithCapturingProcessFires() {
        let hal = FakeMicrophoneHAL()
        hal.processes = [10]
        let (observer, fired) = makeObserver(hal)
        observer.start()

        hal.processes = [10, 12]
        hal.running = [12]
        hal.fire(system, processList)
        #expect(fired.value == 1)

        hal.processes = [10]
        hal.running = []
        hal.fire(system, processList)
        #expect(fired.value == 2)
    }

    @Test("a failed process-list query keeps the current listeners")
    func failedQueryKeepsListeners() {
        let hal = FakeMicrophoneHAL()
        hal.processes = [10, 11]
        let (observer, fired) = makeObserver(hal)
        observer.start()

        hal.processes = nil
        hal.fire(system, processList)
        #expect(hal.observedProcesses == [10, 11])
        #expect(hal.removed.isEmpty)
        #expect(fired.value == 0)
    }

    @Test("a process whose listener cannot be added is retried on the next list change")
    func failedAttachIsRetried() {
        let hal = FakeMicrophoneHAL()
        hal.processes = [10, 11]
        hal.failingObjects = [11]
        let (observer, _) = makeObserver(hal)
        observer.start()
        #expect(hal.observedProcesses == [10])

        hal.failingObjects = []
        hal.fire(system, processList)
        #expect(hal.observedProcesses == [10, 11])
    }

    @Test("stop removes every listener it added")
    func stopRemovesAll() {
        let hal = FakeMicrophoneHAL()
        hal.processes = [10, 11]
        let (observer, _) = makeObserver(hal)
        observer.start()
        hal.processes = [11, 12]
        hal.fire(system, processList)

        observer.stop()
        #expect(hal.listeners.isEmpty)
        #expect(hal.removed.count == hal.addCount)
        #expect(Set(hal.removed).count == hal.removed.count)
    }

    @Test("a second start leaves exactly one set of listeners")
    func restartDoesNotAccumulate() {
        let hal = FakeMicrophoneHAL()
        hal.processes = [10, 11]
        let (observer, fired) = makeObserver(hal)
        for _ in 0..<4 {
            observer.start()
        }
        #expect(hal.listeners.count == 4)
        #expect(hal.listenerCount(system, processList) == 1)
        #expect(hal.addCount - hal.removed.count == 4)

        hal.running = [10]
        hal.fire(10, input)
        #expect(fired.value == 1)
    }

    @Test("after an audio service restart listeners are re-established, the baseline is retaken and it fires once")
    func serviceRestartReestablishes() throws {
        let hal = FakeMicrophoneHAL()
        hal.processes = [10, 11]
        hal.running = [10]
        let (observer, fired) = makeObserver(hal)
        observer.start()
        let addedAtStart = hal.addCount

        // The restarted service has new process objects; the old listeners are gone.
        let restartHandlers = hal.dropAllListeners()
        hal.processes = [20, 21]
        hal.running = [21]
        let restart = try #require(restartHandlers.first)
        #expect(restartHandlers.count == 1)
        restart()

        #expect(fired.value == 1)
        #expect(hal.observedProcesses == [20, 21])
        #expect(hal.listenerCount(system, processList) == 1)
        #expect(hal.listenerCount(system, restarted) == 1)
        // Stale listeners are removed best-effort before new ones are added.
        #expect(hal.removed.count == addedAtStart)

        // 21 was capturing when the baseline was retaken.
        hal.fire(21, input)
        #expect(fired.value == 1)
        hal.running = []
        hal.fire(21, input)
        #expect(fired.value == 2)

        observer.stop()
        #expect(hal.listeners.isEmpty)
        #expect(hal.removed.count == hal.addCount)
    }
}

/// `CoreAudioMicrophoneHAL` with the two HAL calls replaced by recorders; no audio service is involved.
@MainActor
@Suite("CoreAudio microphone HAL adapter")
struct CoreAudioMicrophoneHALTests {
    private struct Call {
        var object: AudioObjectID
        var selector: AudioObjectPropertySelector
        var proc: AudioObjectPropertyListenerProc
        /// Bit pattern of the client data.
        var clientData: UInt
    }

    private final class Recorder {
        var added: [Call] = []
        /// Add calls answered with `addStatus` when that is an error.
        var refused: [Call] = []
        var removed: [Call] = []
        var addStatus: OSStatus = noErr
        var removeStatus: OSStatus = noErr
    }

    private final class Counter {
        var value = 0
    }

    private let system = AudioObjectID(kAudioObjectSystemObject)
    private let selector = kAudioHardwarePropertyProcessObjectList

    private func makeHAL() -> (CoreAudioMicrophoneHAL, Recorder) {
        let recorder = Recorder()
        let hal = CoreAudioMicrophoneHAL(
            add: { object, address, proc, clientData in
                let call = Call(object: object, selector: address.pointee.mSelector, proc: proc,
                                clientData: UInt(bitPattern: clientData))
                guard recorder.addStatus == noErr else {
                    recorder.refused.append(call)
                    return recorder.addStatus
                }
                recorder.added.append(call)
                return noErr
            },
            remove: { object, address, proc, clientData in
                recorder.removed.append(Call(object: object, selector: address.pointee.mSelector, proc: proc,
                                             clientData: UInt(bitPattern: clientData)))
                return recorder.removeStatus
            })
        return (hal, recorder)
    }

    /// Calls the listener proc on a background thread, like the HAL does, and returns once the main queue
    /// has run everything the proc put on it.
    private func deliver(_ call: Call) async {
        let (object, selector, proc, clientData) = (call.object, call.selector, call.proc, call.clientData)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.global().async {
                var address = AudioObjectPropertyAddress(mSelector: selector,
                                                         mScope: kAudioObjectPropertyScopeGlobal,
                                                         mElement: kAudioObjectPropertyElementMain)
                _ = proc(object, 1, &address, UnsafeMutableRawPointer(bitPattern: clientData))
                DispatchQueue.main.async { continuation.resume() }
            }
        }
    }

    @Test("a removed listener is taken off the HAL with the identity it was added with and is not called again")
    func removedListenerIsNotCalledAgain() async throws {
        let (hal, recorder) = makeHAL()
        let fired = Counter()
        let token = try #require(hal.addListener(object: system, selector: selector) { fired.value += 1 })
        let added = try #require(recorder.added.first)
        #expect(recorder.added.count == 1)
        #expect(added.object == system)
        #expect(added.selector == selector)
        #expect(added.clientData == token.rawValue)

        await deliver(added)
        #expect(fired.value == 1)

        recorder.removeStatus = kAudioHardwareBadObjectError
        #expect(hal.remove(token) == kAudioHardwareBadObjectError)
        let removed = try #require(recorder.removed.first)
        #expect(recorder.removed.count == 1)
        #expect(removed.object == added.object)
        #expect(removed.selector == added.selector)
        #expect(removed.clientData == added.clientData)
        #expect(unsafeBitCast(removed.proc, to: UInt.self) == unsafeBitCast(added.proc, to: UInt.self))

        await deliver(added)
        #expect(fired.value == 1)

        // A second removal has nothing to remove and does not reach the HAL.
        #expect(hal.remove(token) == nil)
        #expect(recorder.removed.count == 1)
    }

    @Test("a change already on its way when the listener is removed does not call the handler")
    func removalWinsOverPendingCallback() async throws {
        let (hal, recorder) = makeHAL()
        let fired = Counter()
        let token = try #require(hal.addListener(object: system, selector: selector) { fired.value += 1 })
        let added = try #require(recorder.added.first)

        // The proc has queued its hop to the main queue; the removal runs before that hop.
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        _ = added.proc(system, 1, &address, UnsafeMutableRawPointer(bitPattern: added.clientData))
        hal.removeListener(token)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async { continuation.resume() }
        }
        #expect(fired.value == 0)
    }

    @Test("a listener the HAL refuses gets no token and is never called")
    func refusedListenerIsNotInstalled() async throws {
        let (hal, recorder) = makeHAL()
        let fired = Counter()
        recorder.addStatus = kAudioHardwareBadObjectError
        #expect(hal.addListener(object: system, selector: selector) { fired.value += 1 } == nil)
        #expect(recorder.added.isEmpty)

        // A callback carrying the client data of the refused call finds no handler.
        await deliver(try #require(recorder.refused.first))
        #expect(fired.value == 0)
    }
}
