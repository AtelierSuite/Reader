import Foundation

/// Lets a fixed number of operations run at once; the rest wait their turn.
actor AsyncLimiter {

    private let capacity: Int
    private var running = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(capacity: Int) {
        self.capacity = capacity
    }

    private func acquire() async {
        guard running >= capacity else {
            running += 1
            return
        }
        await withCheckedContinuation { waiters.append($0) }
    }

    private func release() {
        guard !waiters.isEmpty else {
            running -= 1
            return
        }
        waiters.removeFirst().resume()
    }

    nonisolated func run<Value: Sendable>(_ operation: @Sendable () async -> Value) async -> Value {
        await acquire()
        let value = await operation()
        await release()
        return value
    }
}
