import Foundation

/// Matches when another context is currently active. The coordinator keeps `contexts` and
/// `activeContextIDs` up to date.
///
/// Parameters: `context` = UUID string of the context that must be active.
@MainActor
public final class ContextEvidenceSource: EvidenceSource {
    public let id: SourceID = .contextEvidence
    public let name = "Active Context"
    public let ruleTypes: [RuleType] = [.contextActive]
    public let status: SourceStatus = .ok

    /// All known contexts (used for suggestions).
    public var contexts: [ContextItem] = []
    public var activeContextIDs: Set<UUID> = []

    public init() {}

    public func matches(_ rule: Rule) -> Bool? {
        // TODO(task 5): evaluate every object (ANY); today only the first object is used.
        guard let text = rule.objects.first?["context"], let contextID = UUID(uuidString: text) else { return nil }
        return activeContextIDs.contains(contextID)
    }

    public func suggestions() -> [RuleSuggestion] {
        contexts.map {
            RuleSuggestion(type: .contextActive, parameter: ["context": $0.id.uuidString],
                           description: "Context \($0.name) is active")
        }
    }
}
