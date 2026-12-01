import Foundation

public extension PodcastDownloadManager {

    func markCompleted(articleID: Int64) {
        log("PodcastDownload", "Download completed for article \(articleID)")
        activeDownloads[articleID] = DownloadProgress(state: .completed, progress: 1.0)
        downloadTasks[articleID] = nil
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1))
            if self?.activeDownloads[articleID]?.state == .completed {
                self?.activeDownloads[articleID] = nil
            }
        }
    }

    func markFailed(articleID: Int64, error: String) {
        log("PodcastDownload", "Download failed for article \(articleID): \(error)")
        activeDownloads[articleID] = DownloadProgress(
            state: .failed,
            progress: 0,
            error: error
        )
        downloadTasks[articleID] = nil
    }
}
