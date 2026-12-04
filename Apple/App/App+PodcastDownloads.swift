import UIKit
import Hanami

extension SakuraRSSApp {

    /// Runs when the system wakes the app for episode downloads that finished while it was closed.
    nonisolated static func finishBackgroundPodcastDownloads() async {
        DatabaseSuspensionGate.shared.beginActivity()
        await PodcastDownloadManager.shared.backgroundEventsDelivered()
        await Task.detached(priority: .userInitiated) {
            DatabaseSuspensionGate.shared.endActivity()
            LogManager.shared.flush()
        }.value
    }

    @MainActor
    static func allowPodcastTranscriptionOnlyWhileOpen() {
        PodcastTranscriptionQueue.shared.canStartWork = {
            UIApplication.shared.applicationState != .background
        }
    }
}
