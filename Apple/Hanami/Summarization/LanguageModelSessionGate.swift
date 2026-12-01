import Foundation

/// Concurrent on-device model sessions each hold their own context in memory
/// and heat the device quickly, so background generation takes turns.
public actor LanguageModelSessionGate {

    public static let shared = LanguageModelSessionGate()

    private var isOccupied = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func acquire() async {
        guard isOccupied else {
            isOccupied = true
            return
        }
        await withCheckedContinuation { waiters.append($0) }
    }

    func release() {
        guard !waiters.isEmpty else {
            isOccupied = false
            return
        }
        waiters.removeFirst().resume()
    }
}

public func withLanguageModelSessionGate<Value: Sendable>(
    _ operation: () async throws -> Value
) async rethrows -> Value {
    await LanguageModelSessionGate.shared.acquire()
    do {
        let value = try await operation()
        await LanguageModelSessionGate.shared.release()
        return value
    } catch {
        await LanguageModelSessionGate.shared.release()
        throw error
    }
}
