import Foundation

/// Computes per-context confidence ("guesses") from rules.
///
/// Every matching rule with confidence `c` on context X contributes to X and each descendant D:
/// `acc[D] *= 1 − c·(1 − 0.03·(depth(D) − depth(X)))`, and `guess[D] = 1 − acc[D]` (noisy-OR).
public enum ConfidenceEngine {
    /// Confidence lost per tree level when a rule propagates to descendants.
    public static let decayPerLevel = 0.03

    /// - Parameters:
    ///   - rules: all rules; disabled rules and rules for unknown contexts are ignored.
    ///   - isMatch: evaluates a rule against its evidence source (before `negate`).
    ///     Returns `nil` when the source is disabled or has no data; such rules are ignored.
    ///   - tree: the context tree.
    /// - Returns: a guess in 0...1 for every context in `tree` (0 when no rule matches).
    public static func guesses(
        rules: [Rule],
        isMatch: (Rule) -> Bool?,
        tree: ContextTree
    ) -> [UUID: Double] {
        var accumulator: [UUID: Double] = [:]
        for context in tree.contexts {
            accumulator[context.id] = 1
        }

        for rule in rules where rule.enabled {
            guard let matched = isMatch(rule), matched != rule.negate else { continue }
            let ruleDepth = tree.depth(of: rule.contextID)
            for descendant in tree.subtree(of: rule.contextID) {
                let levels = Double(tree.depth(of: descendant) - ruleDepth)
                // Clamp so very deep subtrees (> 33 levels) do not get a negative contribution.
                let decay = max(0, 1 - decayPerLevel * levels)
                accumulator[descendant, default: 1] *= 1 - rule.confidence * decay
            }
        }

        return accumulator.mapValues { 1 - $0 }
    }
}
