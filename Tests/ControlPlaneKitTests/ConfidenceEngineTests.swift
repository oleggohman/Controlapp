import Foundation
import Testing
@testable import ControlPlaneKit

@Suite("Confidence engine")
struct ConfidenceEngineTests {
    // home
    // └── office
    //     └── desk
    // work
    let home = ContextItem(name: "Home")
    let work = ContextItem(name: "Work")
    var office: ContextItem
    var desk: ContextItem

    init() {
        office = ContextItem(parentID: home.id, name: "Office")
        desk = ContextItem(parentID: office.id, name: "Desk")
    }

    var tree: ContextTree {
        ContextTree(contexts: [home, office, desk, work])
    }

    private func rule(_ context: ContextItem, _ confidence: Double, negate: Bool = false, enabled: Bool = true) -> Rule {
        Rule(type: "test", contextID: context.id, confidence: confidence, negate: negate, enabled: enabled)
    }

    private func close(_ value: Double?, _ expected: Double) -> Bool {
        guard let value else { return false }
        return abs(value - expected) < 1e-9
    }

    @Test("A single matching rule gives its confidence to its context")
    func singleRule() {
        let guesses = ConfidenceEngine.guesses(rules: [rule(work, 0.7)], isMatch: { _ in true }, tree: tree)
        #expect(close(guesses[work.id], 0.7))
        #expect(close(guesses[home.id], 0))
    }

    @Test("Rules on the same context combine as noisy-OR")
    func noisyOr() {
        let rules = [rule(work, 0.6), rule(work, 0.5)]
        let guesses = ConfidenceEngine.guesses(rules: rules, isMatch: { _ in true }, tree: tree)
        #expect(close(guesses[work.id], 0.8))
    }

    @Test("Confidence propagates to descendants with 3% decay per level")
    func childDecay() {
        let guesses = ConfidenceEngine.guesses(rules: [rule(home, 0.8)], isMatch: { _ in true }, tree: tree)
        #expect(close(guesses[home.id], 0.8))
        #expect(close(guesses[office.id], 0.776))
        #expect(close(guesses[desk.id], 0.752))
        #expect(close(guesses[work.id], 0))
    }

    @Test("Confidence does not propagate to ancestors")
    func noUpwardPropagation() {
        let guesses = ConfidenceEngine.guesses(rules: [rule(desk, 0.9)], isMatch: { _ in true }, tree: tree)
        #expect(close(guesses[desk.id], 0.9))
        #expect(close(guesses[office.id], 0))
        #expect(close(guesses[home.id], 0))
    }

    @Test("Negate inverts the match result")
    func negate() {
        let matching = ConfidenceEngine.guesses(
            rules: [rule(work, 0.7, negate: true)], isMatch: { _ in true }, tree: tree)
        #expect(close(matching[work.id], 0))
        let notMatching = ConfidenceEngine.guesses(
            rules: [rule(work, 0.7, negate: true)], isMatch: { _ in false }, tree: tree)
        #expect(close(notMatching[work.id], 0.7))
    }

    @Test("Disabled rules are ignored")
    func disabledRule() {
        let rules = [rule(work, 0.7, enabled: false), rule(work, 0.5)]
        let guesses = ConfidenceEngine.guesses(rules: rules, isMatch: { _ in true }, tree: tree)
        #expect(close(guesses[work.id], 0.5))
    }

    @Test("Rules whose source is disabled or has no data are ignored, even when negated")
    func disabledSource() {
        let rules = [rule(work, 0.7), rule(home, 0.6, negate: true)]
        let guesses = ConfidenceEngine.guesses(rules: rules, isMatch: { _ in nil }, tree: tree)
        #expect(close(guesses[work.id], 0))
        #expect(close(guesses[home.id], 0))
    }

    @Test("Empty input yields zero for every context; empty tree yields nothing")
    func empty() {
        let guesses = ConfidenceEngine.guesses(rules: [], isMatch: { _ in true }, tree: tree)
        #expect(guesses.count == 4)
        #expect(guesses.values.allSatisfy { $0 == 0 })
        #expect(ConfidenceEngine.guesses(rules: [], isMatch: { _ in true }, tree: ContextTree()).isEmpty)
    }

    @Test("Rules for unknown contexts are ignored")
    func unknownContext() {
        let stray = Rule(type: "test", contextID: UUID(), confidence: 0.9)
        let guesses = ConfidenceEngine.guesses(rules: [stray], isMatch: { _ in true }, tree: tree)
        #expect(guesses.count == 4)
        #expect(guesses.values.allSatisfy { $0 == 0 })
    }

    @Test("Decay never produces a negative factor for very deep subtrees")
    func deepDecayClamped() {
        var contexts = [ContextItem(name: "root")]
        for index in 1...40 {
            contexts.append(ContextItem(parentID: contexts[index - 1].id, name: "n\(index)"))
        }
        let deepTree = ContextTree(contexts: contexts)
        let rules = [Rule(type: "test", contextID: contexts[0].id, confidence: 1)]
        let guesses = ConfidenceEngine.guesses(rules: rules, isMatch: { _ in true }, tree: deepTree)
        #expect(guesses.values.allSatisfy { (0...1).contains($0) })
        #expect(close(guesses[contexts[40].id], 0))
    }
}
