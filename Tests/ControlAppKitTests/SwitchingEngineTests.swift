import Foundation
import Testing
@testable import ControlAppKit

@Suite("Switching engine")
struct SwitchingEngineTests {
    let home = UUID()
    let work = UUID()
    let cafe = UUID()

    private func settings(
        smoothing: Bool = true,
        multiple: Bool = false,
        threshold: Double = 0.75,
        defaultContext: UUID? = nil,
        enabled: Bool = true
    ) -> Settings {
        var settings = Settings()
        settings.switchSmoothing = smoothing
        settings.allowMultipleActiveContexts = multiple
        settings.minimumConfidence = threshold
        settings.useDefaultContext = defaultContext != nil
        settings.defaultContextID = defaultContext
        settings.enableSwitching = enabled
        return settings
    }

    private func guesses(home: Double = 0, work: Double = 0, cafe: Double = 0) -> [UUID: Double] {
        [self.home: home, self.work: work, self.cafe: cafe]
    }

    @Test("Only contexts meeting the minimum confidence are selected")
    func threshold() {
        var engine = SwitchingEngine()
        let below = engine.evaluate(
            guesses: guesses(work: 0.74), currentActive: [], settings: settings(smoothing: false))
        #expect(below.newActive.isEmpty)
        #expect(!below.changed)

        let atThreshold = engine.evaluate(
            guesses: guesses(work: 0.75), currentActive: [], settings: settings(smoothing: false))
        #expect(atThreshold.newActive == [work])
        #expect(atThreshold.changed)
    }

    @Test("Single mode picks the most confident context")
    func singleModeArgmax() {
        var engine = SwitchingEngine()
        let decision = engine.evaluate(
            guesses: guesses(home: 0.8, work: 0.9, cafe: 0.85), currentActive: [home],
            settings: settings(smoothing: false))
        #expect(decision.newActive == [work])
    }

    @Test("Single mode keeps the current context on a tie")
    func singleModeTieKeepsCurrent() {
        var engine = SwitchingEngine()
        let decision = engine.evaluate(
            guesses: guesses(home: 0.9, work: 0.9), currentActive: [work], settings: settings(smoothing: false))
        #expect(decision.newActive == [work])
        #expect(!decision.changed)
    }

    @Test("Smoothing requires the candidate to win two consecutive cycles")
    func smoothingTwoCycles() {
        var engine = SwitchingEngine()
        let first = engine.evaluate(guesses: guesses(work: 0.9), currentActive: [home], settings: settings())
        #expect(first.newActive == [home])
        #expect(!first.changed)
        #expect(engine.smoothCounter == 1)
        #expect(engine.pendingActivate == [work])
        #expect(engine.pendingDeactivate == [home])

        let second = engine.evaluate(guesses: guesses(work: 0.9), currentActive: [home], settings: settings())
        #expect(second.newActive == [work])
        #expect(second.changed)
        #expect(engine.smoothCounter == 0)
        #expect(engine.pendingActivate.isEmpty)
        #expect(engine.pendingDeactivate.isEmpty)
    }

    @Test("A candidate change mid-wait restarts smoothing")
    func smoothingCandidateChangeRestarts() {
        var engine = SwitchingEngine()
        _ = engine.evaluate(guesses: guesses(work: 0.9), currentActive: [home], settings: settings())
        // Different winner: intersection with the previous candidates is empty, nothing switches,
        // and the old context is not dropped on its own.
        let second = engine.evaluate(guesses: guesses(cafe: 0.9), currentActive: [home], settings: settings())
        #expect(second.newActive == [home])
        #expect(!second.changed)
        #expect(engine.pendingActivate == [cafe])
        #expect(engine.smoothCounter == 1)

        let third = engine.evaluate(guesses: guesses(cafe: 0.9), currentActive: [home], settings: settings())
        #expect(third.newActive == [cafe])
        #expect(engine.smoothCounter == 0)
    }

    @Test("A cycle where nothing qualifies breaks the consecutive streak")
    func smoothingInterruptedByEmptyCycle() {
        var engine = SwitchingEngine()
        _ = engine.evaluate(guesses: guesses(work: 0.9), currentActive: [home], settings: settings())
        let gap = engine.evaluate(guesses: guesses(), currentActive: [home], settings: settings())
        #expect(gap.newActive == [home])
        #expect(engine.smoothCounter == 0)
        let third = engine.evaluate(guesses: guesses(work: 0.9), currentActive: [home], settings: settings())
        #expect(third.newActive == [home])
        #expect(engine.smoothCounter == 1)
    }

    @Test("Smoothing off applies the target immediately")
    func smoothingOffImmediate() {
        var engine = SwitchingEngine()
        let decision = engine.evaluate(
            guesses: guesses(work: 0.9), currentActive: [home], settings: settings(smoothing: false))
        #expect(decision.newActive == [work])
        #expect(decision.changed)
        #expect(engine.smoothCounter == 0)
    }

    @Test("Default context is applied immediately, bypassing smoothing")
    func defaultFallbackImmediate() {
        var engine = SwitchingEngine()
        _ = engine.evaluate(guesses: guesses(work: 0.9), currentActive: [home], settings: settings(defaultContext: cafe))
        let decision = engine.evaluate(
            guesses: guesses(work: 0.1), currentActive: [home], settings: settings(defaultContext: cafe))
        #expect(decision.newActive == [cafe])
        #expect(decision.changed)
        #expect(engine.smoothCounter == 0)
        #expect(engine.pendingActivate.isEmpty)
        #expect(engine.pendingDeactivate.isEmpty)
    }

    @Test("Default context also replaces all active contexts in multi mode")
    func defaultFallbackMultiMode() {
        var engine = SwitchingEngine()
        let decision = engine.evaluate(
            guesses: guesses(), currentActive: [home, work], settings: settings(multiple: true, defaultContext: cafe))
        #expect(decision.newActive == [cafe])
    }

    @Test("Default context that is not a known context is ignored")
    func unknownDefaultIgnored() {
        var engine = SwitchingEngine()
        let decision = engine.evaluate(
            guesses: guesses(), currentActive: [home], settings: settings(defaultContext: UUID()))
        #expect(decision.newActive == [home])
        #expect(!decision.changed)
    }

    @Test("Current contexts are kept when nothing qualifies and there is no default")
    func keepCurrentWithoutDefault() {
        var engine = SwitchingEngine()
        for smoothing in [true, false] {
            let decision = engine.evaluate(
                guesses: guesses(work: 0.2), currentActive: [home], settings: settings(smoothing: smoothing))
            #expect(decision.newActive == [home])
            #expect(!decision.changed)
        }
        var multi = SwitchingEngine()
        let decision = multi.evaluate(
            guesses: guesses(), currentActive: [home, work], settings: settings(multiple: true))
        #expect(decision.newActive == [home, work])
    }

    @Test("Multi mode activates and deactivates per context")
    func multiModeActivateDeactivate() {
        let multi = settings(smoothing: false, multiple: true)
        var engine = SwitchingEngine()
        let first = engine.evaluate(guesses: guesses(home: 0.8, work: 0.9), currentActive: [], settings: multi)
        #expect(first.newActive == [home, work])

        let second = engine.evaluate(
            guesses: guesses(home: 0.8, cafe: 0.9), currentActive: first.newActive, settings: multi)
        #expect(second.newActive == [home, cafe])
    }

    @Test("Multi mode with smoothing confirms each element independently")
    func multiModeSmoothing() {
        let multi = settings(multiple: true)
        var engine = SwitchingEngine()
        // Cycle 1: work and cafe are candidates; home is a deactivation candidate.
        let first = engine.evaluate(guesses: guesses(work: 0.9, cafe: 0.9), currentActive: [home], settings: multi)
        #expect(first.newActive == [home])
        #expect(engine.pendingActivate == [work, cafe])
        #expect(engine.pendingDeactivate == [home])

        // Cycle 2: only work survives; home now qualifies again so its deactivation is dropped.
        let second = engine.evaluate(guesses: guesses(home: 0.9, work: 0.9), currentActive: [home], settings: multi)
        #expect(second.newActive == [home, work])
        #expect(engine.pendingActivate.isEmpty)
        #expect(engine.pendingDeactivate.isEmpty)
        #expect(engine.smoothCounter == 0)
    }

    @Test("Sticky forced contexts block automatic switching")
    func stickyBlocks() {
        var engine = SwitchingEngine()
        for _ in 0..<3 {
            let decision = engine.evaluate(
                guesses: guesses(work: 0.9), currentActive: [home], settings: settings(defaultContext: cafe),
                isSticky: true)
            #expect(decision.newActive == [home])
            #expect(!decision.changed)
        }
        #expect(engine.smoothCounter == 0)
        #expect(engine.pendingActivate.isEmpty)
    }

    @Test("Disabled switching never changes contexts")
    func switchingDisabled() {
        var engine = SwitchingEngine()
        for _ in 0..<3 {
            let decision = engine.evaluate(
                guesses: guesses(), currentActive: [home],
                settings: settings(smoothing: false, defaultContext: cafe, enabled: false))
            #expect(decision.newActive == [home])
            #expect(!decision.changed)
        }
    }

    @Test("Stale candidates do not survive a disabled period")
    func disabledClearsPending() {
        var engine = SwitchingEngine()
        _ = engine.evaluate(guesses: guesses(work: 0.9), currentActive: [home], settings: settings())
        _ = engine.evaluate(guesses: guesses(work: 0.9), currentActive: [home], settings: settings(enabled: false))
        let decision = engine.evaluate(guesses: guesses(work: 0.9), currentActive: [home], settings: settings())
        #expect(decision.newActive == [home])
        #expect(engine.smoothCounter == 1)
    }

    @Test("No change when the target equals the current set")
    func noOpWhenTargetEqualsCurrent() {
        var engine = SwitchingEngine()
        for smoothing in [true, false] {
            let decision = engine.evaluate(
                guesses: guesses(work: 0.9), currentActive: [work], settings: settings(smoothing: smoothing))
            #expect(decision.newActive == [work])
            #expect(!decision.changed)
            #expect(engine.smoothCounter == 0)
        }
    }

    @Test("Single mode shrinks two active contexts to the winner after two cycles")
    func singleModeShrinksMultipleActive() {
        // Multi mode was switched off while two contexts were active.
        var engine = SwitchingEngine()
        let first = engine.evaluate(
            guesses: guesses(home: 0.8, work: 0.9), currentActive: [home, work], settings: settings())
        #expect(first.newActive == [home, work])
        #expect(engine.smoothCounter == 1)
        let second = engine.evaluate(
            guesses: guesses(home: 0.8, work: 0.9), currentActive: [home, work], settings: settings())
        #expect(second.newActive == [work])
        #expect(second.changed)
        #expect(engine.smoothCounter == 0)
    }

    @Test("Single mode still keeps the current context until its replacement is confirmed")
    func singleModeHoldsCurrentWhileReplacementPending() {
        var engine = SwitchingEngine()
        // Home is a deactivation candidate for two cycles, but the replacement changes in between.
        _ = engine.evaluate(guesses: guesses(work: 0.9), currentActive: [home], settings: settings())
        let decision = engine.evaluate(guesses: guesses(cafe: 0.9), currentActive: [home], settings: settings())
        #expect(decision.newActive == [home])
        #expect(!decision.changed)
    }

    @Test("Empty guesses with nothing active stay empty")
    func emptyInput() {
        var engine = SwitchingEngine()
        let decision = engine.evaluate(guesses: [:], currentActive: [], settings: settings())
        #expect(decision.newActive.isEmpty)
        #expect(!decision.changed)
    }
}


// MARK: - Decision target and reason

extension SwitchingEngineTests {
    @Test("Disabled switching reports the disabled reason and still names the target")
    func reasonDisabled() {
        var engine = SwitchingEngine()
        let decision = engine.evaluate(
            guesses: guesses(work: 0.9), currentActive: [home], settings: settings(enabled: false))
        #expect(decision.reason == .disabled)
        #expect(decision.target == [work])
        #expect(decision.newActive == [home])
    }

    @Test("Sticky contexts report the sticky reason")
    func reasonSticky() {
        var engine = SwitchingEngine()
        let decision = engine.evaluate(
            guesses: guesses(work: 0.9), currentActive: [home], settings: settings(), isSticky: true)
        #expect(decision.reason == .sticky)
        #expect(decision.target == [work])
        #expect(!decision.changed)
    }

    @Test("An empty target with a known default context reports emptyTargetDefault")
    func reasonEmptyTargetDefault() {
        var engine = SwitchingEngine()
        let decision = engine.evaluate(
            guesses: guesses(work: 0.1), currentActive: [home], settings: settings(defaultContext: cafe))
        #expect(decision.reason == .emptyTargetDefault)
        #expect(decision.target.isEmpty)
        #expect(decision.newActive == [cafe])
    }

    @Test("An empty target without a usable default reports emptyTargetKeep")
    func reasonEmptyTargetKeep() {
        var engine = SwitchingEngine()
        let decision = engine.evaluate(guesses: guesses(), currentActive: [home], settings: settings())
        #expect(decision.reason == .emptyTargetKeep)
        #expect(decision.target.isEmpty)
        #expect(decision.newActive == [home])
    }

    @Test("A first smoothing cycle reports smoothingPending with the pending sets")
    func reasonSmoothingPending() {
        var engine = SwitchingEngine()
        let decision = engine.evaluate(guesses: guesses(work: 0.9), currentActive: [home], settings: settings())
        #expect(decision.reason == .smoothingPending)
        #expect(decision.target == [work])
        #expect(decision.pendingActivate == [work])
        #expect(decision.pendingDeactivate == [home])
        #expect(!decision.changed)
    }

    @Test("A confirmed change reports applied with nothing pending", arguments: [false, true])
    func reasonApplied(smoothing: Bool) {
        var engine = SwitchingEngine()
        let config = settings(smoothing: smoothing)
        if smoothing {
            _ = engine.evaluate(guesses: guesses(work: 0.9), currentActive: [home], settings: config)
        }
        let decision = engine.evaluate(guesses: guesses(work: 0.9), currentActive: [home], settings: config)
        #expect(decision.reason == .applied)
        #expect(decision.target == [work])
        #expect(decision.pendingActivate.isEmpty)
        #expect(decision.pendingDeactivate.isEmpty)
        #expect(decision.changed)
    }

    @Test("A target equal to the active set reports unchanged", arguments: [false, true])
    func reasonUnchanged(smoothing: Bool) {
        var engine = SwitchingEngine()
        let decision = engine.evaluate(
            guesses: guesses(work: 0.9), currentActive: [work], settings: settings(smoothing: smoothing))
        #expect(decision.reason == .unchanged)
        #expect(decision.target == [work])
        #expect(!decision.changed)
    }

    @Test("A mixed outcome is applied while the unconfirmed contexts stay pending")
    func reasonMixedSmoothing() {
        let multi = settings(multiple: true)
        var engine = SwitchingEngine()
        _ = engine.evaluate(guesses: guesses(work: 0.9), currentActive: [], settings: multi)
        // Work is confirmed now; cafe is a new candidate and waits for its second cycle.
        let decision = engine.evaluate(guesses: guesses(work: 0.9, cafe: 0.9), currentActive: [], settings: multi)
        #expect(decision.reason == .applied)
        #expect(decision.newActive == [work])
        #expect(decision.target == [work, cafe])
        #expect(decision.pendingActivate == [cafe])
        #expect(decision.pendingDeactivate.isEmpty)
    }
}
