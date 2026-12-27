import Foundation

public extension FeedManager {

    /// `keeping` is content still open somewhere, which is never cleaned up.
    @discardableResult
    func deleteArticlesAndVacuum(
        olderThan date: Date?, includeBookmarks: Bool = false, keeping: Set<Int64> = []
    ) async -> Bool {
        let cutoff = date ?? Date()
        let database = database
        guard let deletedStatusSyncIDs = await Self.performCleanupAndVacuum(
            database: database,
            olderThan: date,
            includeBookmarks: includeBookmarks,
            keeping: keeping
        ) else { return false }
        UserDefaults.standard.set(cutoff.timeIntervalSince1970, forKey: "Content.CutoffDate")
        CloudSyncEngine.shared.noteItemStatusesDeleted(syncIDs: deletedStatusSyncIDs)
        SpotlightIndexer.removeAllArticles()
        await loadFromDatabaseInBackground()
        reindexAllArticlesInSpotlight()
        return true
    }

    @concurrent
    private nonisolated static func performCleanupAndVacuum(
        database: DatabaseManager,
        olderThan date: Date?,
        includeBookmarks: Bool,
        keeping: Set<Int64>
    ) async -> [String]? {
        await withBackgroundActivity(reason: "article-cleanup") {
            guard !Task.isCancelled else { return nil }
            let syncIDs: [String]
            do {
                syncIDs = try database.deleteItemsAndQueueStatusDeletions(
                    olderThan: date, includeBookmarks: includeBookmarks, keeping: keeping
                )
            } catch {
                log("CloudSyncEngine", "Cleanup rolled back: \(error)")
                return nil
            }
            guard !Task.isCancelled else { return syncIDs }
            if let date {
                try? database.clearImageCache(olderThan: date)
            } else {
                try? database.clearImageCache()
            }
            guard !Task.isCancelled else { return syncIDs }
            database.trimImageCacheToLimit()
            guard !Task.isCancelled else { return syncIDs }
            try? database.vacuum()
            PodcastDownloadManager.cleanupOrphanedDownloads()
            return syncIDs
        }
    }
}
