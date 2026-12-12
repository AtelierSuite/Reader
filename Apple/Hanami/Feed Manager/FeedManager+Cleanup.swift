import Foundation

public extension FeedManager {

    /// `keeping` is content still open somewhere, which is never cleaned up.
    func deleteArticlesAndVacuum(
        olderThan date: Date?, includeBookmarks: Bool = false, keeping: Set<Int64> = []
    ) async {
        let cutoff = date ?? Date()
        UserDefaults.standard.set(cutoff.timeIntervalSince1970, forKey: "Content.CutoffDate")
        let database = database
        let deletedStatusSyncIDs = await Self.performCleanupAndVacuum(
            database: database,
            olderThan: date,
            includeBookmarks: includeBookmarks,
            keeping: keeping
        )
        CloudSyncEngine.shared.noteItemStatusesDeleted(syncIDs: deletedStatusSyncIDs)
        SpotlightIndexer.removeAllArticles()
        await loadFromDatabaseInBackground()
    }

    @concurrent
    private nonisolated static func performCleanupAndVacuum(
        database: DatabaseManager,
        olderThan date: Date?,
        includeBookmarks: Bool,
        keeping: Set<Int64>
    ) async -> [String] {
        await withBackgroundActivity(reason: "article-cleanup") {
            guard !Task.isCancelled else { return [] }
            var syncIDs: [String] = []
            if let date {
                syncIDs = (try? database.uploadedStatusSyncIDs(
                    olderThan: date, includeBookmarks: includeBookmarks, keeping: keeping)) ?? []
                guard !Task.isCancelled else { return syncIDs }
                try? database.deleteArticles(olderThan: date, includeBookmarks: includeBookmarks, keeping: keeping)
                guard !Task.isCancelled else { return syncIDs }
                try? database.clearImageCache(olderThan: date)
            } else {
                syncIDs = (try? database.allUploadedStatusSyncIDs(
                    includeBookmarks: includeBookmarks, keeping: keeping)) ?? []
                guard !Task.isCancelled else { return syncIDs }
                try? database.deleteAllArticlesOnly(includeBookmarks: includeBookmarks, keeping: keeping)
                guard !Task.isCancelled else { return syncIDs }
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
