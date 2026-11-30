import CoreAudio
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

    @Test("stop removes every listener it added and silences the observer")
    func stopRemovesAll() {
        let hal = FakeMicrophoneHAL()
        hal.processes = [10, 11]
        let (observer, fired) = makeObserver(hal)
        observer.start()
        hal.processes = [11, 12]
        hal.fire(system, processList)

        observer.stop()
        #expect(hal.listeners.isEmpty)
        #expect(hal.removed.count == hal.addCount)
        #expect(Set(hal.removed).count == hal.removed.count)

        hal.running = [11]
        hal.fire(11, input)
        hal.fire(system, processList)
        #expect(fired.value == 0)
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
