import Foundation

public enum BackgroundActivity {

    public static var isInFlight: Bool {
        BackgroundActivityAssertion.shared.isActive
    }
}

/// Runs `operation` while holding a background-execution assertion so the system
/// defers app suspension until the work finishes. This prevents the `0xdead10cc`
/// watchdog kill that occurs when the process is suspended while it still holds a
/// SQLite lock or an in-flight WAL checkpoint. If the assertion expires before the
/// work completes, the work is cancelled so the database connection is left with no
/// open transaction. Cancellation of the calling task is also forwarded.
nonisolated func withBackgroundActivity<Value: Sendable>(
    reason: String,
    _ operation: @escaping @Sendable () async throws -> Value
) async throws -> Value {
    let cancellation = TaskCancellationBox()
    let token = BackgroundActivityAssertion.shared.acquire(reason: reason) {
        cancellation.cancel()
    }
    let work = Task { try await operation() }
    cancellation.setCancelAction { work.cancel() }
    return try await withTaskCancellationHandler {
        defer { BackgroundActivityAssertion.shared.relinquish(token) }
        return try await work.value
    } onCancel: {
        cancellation.cancel()
    }
}

nonisolated func withBackgroundActivity<Value: Sendable>(
    reason: String,
    _ operation: @escaping @Sendable () async -> Value
) async -> Value {
    let cancellation = TaskCancellationBox()
    let token = BackgroundActivityAssertion.shared.acquire(reason: reason) {
        cancellation.cancel()
    }
    let work = Task { await operation() }
    cancellation.setCancelAction { work.cancel() }
    return await withTaskCancellationHandler {
        defer { BackgroundActivityAssertion.shared.relinquish(token) }
        return await work.value
    } onCancel: {
        cancellation.cancel()
    }
}

private nonisolated final class TaskCancellationBox: @unchecked Sendable {

    private let lock = NSLock()
    private var isCancelled = false
    private var cancelAction: (@Sendable () -> Void)?

    func setCancelAction(_ action: @escaping @Sendable () -> Void) {
        lock.lock()
        let shouldCancel = isCancelled
        if !shouldCancel {
            cancelAction = action
        }
        lock.unlock()
        if shouldCancel {
            action()
        }
    }

    func cancel() {
        lock.lock()
        isCancelled = true
        let action = cancelAction
        cancelAction = nil
        lock.unlock()
        action?()
    }
}
