import Foundation
import Synchronization

/// Thrown by `withTimeout` when the operation did not finish in time.
struct TimeoutExpired: Error, Hashable, Sendable {}

/// Runs `operation` and returns its result, or throws `TimeoutExpired` once `seconds` have passed.
/// `onExpiry` is called at the moment the time is up, before the caller resumes, so it can mark work the
/// operation still does from then on (the caller itself resumes only once its executor is free).
///
/// On expiry the operation's task is cancelled and left behind: the caller continues even when the
/// operation ignores cancellation and never returns. That is the point, and the reason this is not a task
/// group, which would wait for the stuck child.
func withTimeout<T: Sendable>(
    _ seconds: TimeInterval, onExpiry: @escaping @Sendable () -> Void = {},
    operation: @escaping @Sendable () async throws -> T
) async throws -> T {
    // `Duration` traps on values it cannot represent; a year is as good as forever here.
    let limit = seconds.isFinite ? min(max(0, seconds), 31_536_000) : 31_536_000
    // Holds the continuation until the operation or the timeout takes it, whichever is first.
    let waiter = Mutex<CheckedContinuation<T, any Error>?>(nil)

    return try await withCheckedThrowingContinuation { continuation in
        waiter.withLock { $0 = continuation }
        let work = Task<Result<T, any Error>, Never> {
            do {
                return .success(try await operation())
            } catch {
                return .failure(error)
            }
        }
        let watchdog = Task {
            try? await Task.sleep(for: .seconds(limit))
            guard !Task.isCancelled, let waiting = waiter.withLock({ $0.take() }) else { return }
            onExpiry()
            work.cancel()
            waiting.resume(throwing: TimeoutExpired())
        }
        Task {
            let result = await work.value
            watchdog.cancel()
            waiter.withLock { $0.take() }?.resume(with: result)
        }
    }
}
