import Foundation

/// Runs Spotlight work one operation at a time, in the order it was queued,
/// so a removal always finishes before the indexing queued after it.
nonisolated final class SpotlightOperationQueue: @unchecked Sendable {

    static let shared = SpotlightOperationQueue()

    private let lock = NSLock()
    private var lastOperation: Task<Void, Never>?

    func enqueue(_ operation: @escaping @Sendable () async -> Void) {
        lock.withLock {
            let previous = lastOperation
            lastOperation = Task.detached(priority: .utility) {
                await previous?.value
                await operation()
            }
        }
    }
}
