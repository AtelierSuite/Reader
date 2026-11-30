import UIKit
import Hanami

/// Holds the database gate open while the app is in the foreground and, after it
/// leaves, only until in-flight work finishes, so the process can be suspended
/// without waiting out the background time UIKit grants.
@MainActor
final class AppSuspensionCoordinator {

    static let shared = AppSuspensionCoordinator()

    private var holdsForegroundActivity = false
    private var backgroundTaskID: UIBackgroundTaskIdentifier = .invalid
    private var idleMonitor: Task<Void, Never>?

    /// Also called on `willEnterForeground`, since foreground loads start before
    /// the app becomes active and the gate may still be closed from the last suspension.
    func appDidEnterForeground() {
        idleMonitor?.cancel()
        idleMonitor = nil
        if backgroundTaskID != .invalid {
            UIApplication.shared.endBackgroundTask(backgroundTaskID)
            backgroundTaskID = .invalid
        }
        holdForegroundActivity()
    }

    func appDidEnterBackground(hasPendingWork: @escaping () -> Bool) {
        guard backgroundTaskID == .invalid else { return }
        holdForegroundActivity()
        backgroundTaskID = UIApplication.shared.beginBackgroundTask(withName: "DatabaseSuspension") {
            AppSuspensionCoordinator.shared.releaseForegroundActivity()
        }
        guard backgroundTaskID != .invalid else {
            releaseForegroundActivity()
            return
        }
        idleMonitor?.cancel()
        idleMonitor = Task { [weak self] in
            try? await Task.sleep(for: Self.flushGracePeriod)
            while !Task.isCancelled {
                guard let self else { return }
                if !BackgroundActivity.isInFlight && !hasPendingWork() {
                    self.idleMonitor = nil
                    self.releaseForegroundActivity()
                    return
                }
                try? await Task.sleep(for: Self.idlePollInterval)
            }
        }
    }

    private func holdForegroundActivity() {
        guard !holdsForegroundActivity else { return }
        holdsForegroundActivity = true
        DatabaseSuspensionGate.shared.beginActivity()
    }

    private func releaseForegroundActivity() {
        idleMonitor?.cancel()
        idleMonitor = nil
        let taskID = backgroundTaskID
        backgroundTaskID = .invalid
        guard holdsForegroundActivity else {
            if taskID != .invalid {
                UIApplication.shared.endBackgroundTask(taskID)
            }
            return
        }
        holdsForegroundActivity = false
        let drained = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async {
            DatabaseSuspensionGate.shared.endActivity()
            LogManager.shared.flush()
            drained.signal()
        }
        guard taskID != .invalid else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            _ = drained.wait(timeout: .now() + Self.drainTimeout)
            DispatchQueue.main.async {
                UIApplication.shared.endBackgroundTask(taskID)
            }
        }
    }

    /// The system kills the app if it doesn't end the task shortly after expiry.
    nonisolated private static let drainTimeout: TimeInterval = 2
    /// Lets the writes queued on resigning active reach the database first.
    nonisolated private static let flushGracePeriod: Duration = .seconds(2)
    nonisolated private static let idlePollInterval: Duration = .seconds(1)
}
