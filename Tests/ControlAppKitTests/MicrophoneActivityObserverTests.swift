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
