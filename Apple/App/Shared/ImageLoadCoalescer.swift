import UIKit

/// Views asking for the same image at once share a single load, which is
/// only cancelled once every view waiting on it has gone away.
nonisolated final class ImageLoadCoalescer: @unchecked Sendable {

    static let shared = ImageLoadCoalescer()

    private struct Load {
        let task: Task<UIImage?, Never>
        var waiterCount: Int
    }

    private let lock = NSLock()
    private var loads: [String: Load] = [:]

    func image(forKey key: String, load: @escaping @Sendable () async -> UIImage?) async -> UIImage? {
        let task = lock.withLock {
            if var existing = loads[key] {
                existing.waiterCount += 1
                loads[key] = existing
                return existing.task
            }
            let created = Task.detached { [weak self] in
                let image = await load()
                self?.finish(key)
                return image
            }
            loads[key] = Load(task: created, waiterCount: 1)
            return created
        }
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            abandon(key, task: task)
        }
    }

    private func finish(_ key: String) {
        lock.withLock { loads[key] = nil }
    }

    private func abandon(_ key: String, task: Task<UIImage?, Never>) {
        lock.withLock {
            guard var load = loads[key], load.task == task else { return }
            load.waiterCount -= 1
            if load.waiterCount <= 0 {
                loads[key] = nil
                task.cancel()
            } else {
                loads[key] = load
            }
        }
    }
}
