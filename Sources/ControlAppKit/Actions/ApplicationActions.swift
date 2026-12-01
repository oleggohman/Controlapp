import Foundation

/// Names an app for messages from its `bundleID` and the optional `storedName` saved with the action. Must never
/// return the bundle ID. Called off the main actor.
public typealias ApplicationNameResolver = @Sendable (_ bundleID: String, _ storedName: String?) async -> String

/// Shared behaviour of the Open/Quit Application actions, whose objects are apps (`bundleID`, optional `name`).
public enum ApplicationActions {
    /// How long one app may take to open or quit before it is given up on.
    public static let defaultPerAppTimeout: TimeInterval = 10
    /// Added to the per-app timeouts in `timeLimit`, for the name lookups and the work between apps.
    public static let timeLimitMargin: TimeInterval = 2

    /// Resolver used without a catalog: the stored name, else "Unknown application".
    public static let storedName: ApplicationNameResolver = { _, storedName in
        guard let name = storedName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
            return ApplicationCatalog.unknownName
        }
        return name
    }

    /// The trimmed bundle ID of every object; throws `invalidParameter("bundleID")` when there is none or a row
    /// has none.
    static func bundleIDs(_ objects: [[String: String]]) throws -> [String] {
        guard !objects.isEmpty else { throw ActionError.invalidParameter("bundleID") }
        return try objects.map { try $0.requiredParameter("bundleID") }
    }

    /// `objects.count` per-app timeouts plus the margin, so the coordinator's watchdog never cuts the list short.
    static func timeLimit(_ objects: [[String: String]], perAppTimeout: TimeInterval) -> TimeInterval {
        Double(objects.count) * perAppTimeout + timeLimitMargin
    }

    /// Validates every row, then runs `operation` for each app in row order, giving each `perAppTimeout` seconds and
    /// continuing after a failure. Afterwards throws one `ActionError.failed("Could not <verb> A, B")` naming the failed
    /// apps by display name; the underlying errors are dropped because their text may contain bundle IDs.
    ///
    /// Once the task is cancelled (e.g. the coordinator's watchdog gave up on the action) no further app is started
    /// and `CancellationError` is thrown: nobody waits for the result any more, and the user would not expect apps
    /// to keep opening or quitting in the background.
    static func perform(
        _ objects: [[String: String]], verb: String, perAppTimeout: TimeInterval,
        applicationName: ApplicationNameResolver,
        operation: @escaping @Sendable (_ bundleID: String) async throws -> Void
    ) async throws {
        let bundleIDs = try bundleIDs(objects)
        var failed: [Int] = []
        for (index, bundleID) in bundleIDs.enumerated() {
            try Task.checkCancellation()
            do {
                try await withTimeout(perAppTimeout) { try await operation(bundleID) }
            } catch {
                failed.append(index)
            }
        }
        guard !failed.isEmpty else { return }
        var names: [String] = []
        for index in failed {
            names.append(await applicationName(bundleIDs[index], objects[index]["name"]))
        }
        throw ActionError.failed("Could not \(verb) \(names.joined(separator: ", "))")
    }
}
