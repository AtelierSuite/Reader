import Foundation

public extension PodcastDownloadManager {

    /// Downloads the newest of the episodes a refresh just found.
    func autoDownloadNewEpisodes(articleIDs: [Int64]) {
        guard PodcastAutoDownload.isEnabled, !articleIDs.isEmpty else { return }
        let limit = min(
            PodcastAutoDownload.keepLimit ?? PodcastAutoDownload.newEpisodeLimitPerRefresh,
            PodcastAutoDownload.newEpisodeLimitPerRefresh
        )
        let episodes = ((try? DatabaseManager.shared.articles(withIDs: articleIDs)) ?? [])
            .filter { $0.audioURL != nil }
            .prefix(limit)
        for episode in episodes {
            downloadEpisode(article: episode, isAutomatic: true)
        }
    }

    /// Deletes automatically downloaded episodes beyond the newest ones each show keeps.
    /// Episodes the user downloaded themselves are never removed.
    func removeSurplusAutoDownloads() {
        guard let keepLimit = PodcastAutoDownload.keepLimit else { return }
        let automaticIDs = (try? DatabaseManager.shared.autoDownloadedArticleIDs()) ?? []
        let newestFirst = (try? DatabaseManager.shared.articles(withIDs: automaticIDs)) ?? []
        let episodesByFeed = Dictionary(grouping: newestFirst, by: \.feedID)
        for episodes in episodesByFeed.values {
            for episode in episodes.dropFirst(keepLimit) {
                log("PodcastDownload", "Removing surplus automatic download for article \(episode.id)")
                try? deleteDownload(articleID: episode.id)
            }
        }
    }
}
