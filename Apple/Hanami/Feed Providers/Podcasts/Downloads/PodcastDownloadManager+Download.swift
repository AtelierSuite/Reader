import Foundation

public extension PodcastDownloadManager {

    /// Automatic downloads wait for an unmetered connection and are not transcribed on device.
    func downloadEpisode(article: Article, isAutomatic: Bool = false) {
        guard activeDownloads[article.id]?.state != .downloading, !isDownloaded(articleID: article.id) else {
            log("PodcastDownload", "Skipping download for article \(article.id): already downloading or downloaded")
            return
        }
        guard let audioURLString = article.audioURL,
              let audioURL = URL(string: audioURLString) else {
            log("PodcastDownload", "Download failed for article \(article.id): missing or invalid audio URL")
            if !isAutomatic {
                markFailed(articleID: article.id, error: "Missing audio URL")
            }
            return
        }

        log("PodcastDownload", "Starting download for article \(article.id) from \(audioURL) automatic=\(isAutomatic)")
        var request = URLRequest(url: audioURL)
        #if canImport(Darwin)
        if isAutomatic {
            request.allowsExpensiveNetworkAccess = false
            request.allowsConstrainedNetworkAccess = false
        }
        #endif
        let sessionTask = urlSession.downloadTask(with: request)
        sessionTask.taskDescription = PodcastDownloadTag(
            articleID: article.id,
            isAutomatic: isAutomatic
        ).taskDescription
        downloadTasks[article.id] = sessionTask
        activeDownloads[article.id] = DownloadProgress(state: .downloading, progress: 0)
        sessionTask.resume()
    }

    internal func finishDownload(_ tag: PodcastDownloadTag, relativePath: String) {
        let articleID = tag.articleID
        do {
            log("PodcastDownload", "Storing download path '\(relativePath)' for article \(articleID)")
            try DatabaseManager.shared.setDownloadPath(relativePath, for: articleID)
        } catch {
            markFailed(articleID: articleID, error: error.localizedDescription)
            return
        }
        downloadedIDs.insert(articleID)
        markCompleted(articleID: articleID)
        if tag.isAutomatic {
            try? DatabaseManager.shared.markAutoDownloaded(articleID: articleID)
            removeSurplusAutoDownloads()
        }
        Task {
            let hasPublisherTranscript = await PublisherTranscriptLoader.shared.loadIfNeeded(articleID: articleID)
            if !hasPublisherTranscript, !tag.isAutomatic {
                PodcastTranscriptionQueue.shared.enqueue(articleID: articleID)
            }
        }
    }

    /// Resolves once the system has delivered every event it held for the background session.
    func backgroundEventsDelivered() async {
        await withCheckedContinuation { continuation in
            backgroundEventWaiters.append(continuation)
        }
    }
}
