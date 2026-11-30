import Foundation

/// Speaks text with the system voice. Parameters: `text`.
public struct SpeakAction: ActionHandler {
    public let type: ActionType = .speak
    public let name = "Speak"

    private let actuator: any SystemControlActuator

    public init(actuator: any SystemControlActuator) {
        self.actuator = actuator
    }

    public func validate(_ parameter: [String: String]) throws {
        _ = try parameter.requiredParameter("text")
    }

    /// Longest time speaking `text` may take before it is stopped: 0.5 s per character, at least 30 s.
    /// Generous on purpose: digits and symbols are spoken as whole words ("7" is "seven", a long number
    /// far more), so the limit only has to catch speech that never ends.
    public static func speechTimeout(for text: String) -> TimeInterval {
        max(30, Double(text.count) * 0.5)
    }

    public func timeLimit(_ parameter: [String: String]) -> TimeInterval? {
        Self.speechTimeout(for: (try? parameter.requiredParameter("text")) ?? "")
    }

    public func perform(_ parameter: [String: String]) async throws {
        try await actuator.speak(parameter.requiredParameter("text"))
    }
}
