import Foundation

/// `performExpiringActivity` only holds its assertion for as long as its callback
/// is on the stack, so the callback has to block a thread. Reference-counting a
/// single shared assertion keeps that cost at one blocked thread no matter how
/// many concurrent operations ask for background time.
nonisolated final class BackgroundActivityAssertion: @unchecked Sendable {

    static let shared = BackgroundActivityAssertion()

    private let lock = NSLock()
    private var activeCount = 0
    private var hasActiveAssertion = false
    private var holdsGateActivity = false
    private var release: DispatchSemaphore?
    private var expirationHandlers: [UUID: @Sendable () -> Void] = [:]

    var isActive: Bool {
        lock.withLock { activeCount > 0 }
    }

    func acquire(reason: String, onExpiration: @escaping @Sendable () -> Void) -> UUID {
        let token = UUID()
        lock.lock()
        expirationHandlers[token] = onExpiration
        activeCount += 1
        let startsAssertion = !hasActiveAssertion
        let startsGateActivity: Bool
        if startsAssertion {
            hasActiveAssertion = true
            release = DispatchSemaphore(value: 0)
            startsGateActivity = !holdsGateActivity
            holdsGateActivity = true
        } else {
            startsGateActivity = false
        }
        let semaphore = release
        lock.unlock()
        #if os(macOS) || !canImport(Darwin)
        // macOS and Windows never suspend the app, so there is no expiring activity to hold.
        _ = (startsAssertion, startsGateActivity, semaphore)
        #else
        if startsGateActivity {
            DatabaseSuspensionGate.shared.beginActivity()
        }
        guard startsAssertion, let semaphore else { return token }
        ProcessInfo.processInfo.performExpiringActivity(withReason: reason) { [weak self] expired in
            if expired {
                self?.expire()
            } else {
                semaphore.wait()
            }
        }
        #endif
        return token
    }

    func relinquish(_ token: UUID) {
        lock.lock()
        expirationHandlers[token] = nil
        activeCount = max(0, activeCount - 1)
        var semaphore: DispatchSemaphore?
        var shouldEndGate = false
        if activeCount == 0 && hasActiveAssertion {
            hasActiveAssertion = false
            shouldEndGate = holdsGateActivity
            holdsGateActivity = false
            semaphore = release
            release = nil
        }
        lock.unlock()
        #if os(macOS) || !canImport(Darwin)
        _ = (shouldEndGate, semaphore)
        #else
        if shouldEndGate {
            DispatchQueue.global(qos: .userInitiated).async {
                DatabaseSuspensionGate.shared.endActivity()
                semaphore?.signal()
            }
        } else {
            semaphore?.signal()
        }
        #endif
    }

    private func expire() {
        lock.lock()
        let handlers = Array(expirationHandlers.values)
        expirationHandlers.removeAll()
        hasActiveAssertion = false
        let shouldEndGate = holdsGateActivity
        holdsGateActivity = false
        let semaphore = release
        release = nil
        lock.unlock()
        for handler in handlers {
            handler()
        }
        #if os(macOS) || !canImport(Darwin)
        _ = (shouldEndGate, semaphore)
        #else
        if shouldEndGate {
            DatabaseSuspensionGate.shared.endActivity()
        }
        semaphore?.signal()
        #endif
    }
}
