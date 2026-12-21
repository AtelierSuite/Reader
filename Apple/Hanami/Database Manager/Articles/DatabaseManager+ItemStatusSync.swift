import Foundation
@preconcurrency import SQLite

public nonisolated struct ItemStatusChange: Sendable {
    public let url: String
    public let isRead: Bool
    public let isBookmarked: Bool
    public let modifiedAt: Double
}

public nonisolated extension DatabaseManager {

    // MARK: - Reading Dirty Rows

    func dirtyItemStatuses(limit: Int? = nil, excluding syncIDs: [String] = []) throws -> [ItemStatusChange] {
        var query = articles
            .filter(articleStatusDirty == true)
            .select(articleURL, articleIsRead, articleIsBookmarked, articleStatusModifiedAt)
        if !syncIDs.isEmpty {
            query = query.filter(articleStatusSyncID == nil || !syncIDs.contains(articleStatusSyncID))
        }
        if let limit {
            query = query.limit(limit)
        }
        return try database.rows(query).map { row in
            ItemStatusChange(
                url: row[articleURL],
                isRead: row[articleIsRead],
                isBookmarked: row[articleIsBookmarked],
                modifiedAt: (try? row.get(articleStatusModifiedAt)) ?? 0
            )
        }
    }

    func itemStatus(byStatusSyncID syncID: String) throws -> ItemStatusChange? {
        let query = articles
            .filter(articleStatusSyncID == syncID)
            .select(articleURL, articleIsRead, articleIsBookmarked, articleStatusModifiedAt)
        guard let row = try database.pluck(query) else { return nil }
        return ItemStatusChange(
            url: row[articleURL],
            isRead: row[articleIsRead],
            isBookmarked: row[articleIsBookmarked],
            modifiedAt: (try? row.get(articleStatusModifiedAt)) ?? 0
        )
    }

    // MARK: - Upload Bookkeeping

    func setItemStatusSyncIDs(_ pairs: [(url: String, syncID: String)]) throws {
        guard !pairs.isEmpty else { return }
        try database.joinableTransaction {
            for pair in pairs {
                _ = try database.run(
                    articles.filter(articleURL == pair.url).update(articleStatusSyncID <- pair.syncID)
                )
            }
        }
    }

    // MARK: - Applying Remote Status

    /// Applies a status record fetched from CloudKit. Last-writer-wins on the
    /// user-modified timestamp; never marks the row dirty so applying a remote
    /// change is not echoed back.
    @discardableResult
    func applyRemoteItemStatus(
        url: String, isRead: Bool, isBookmarked: Bool, modifiedAt: Double, syncID: String
    ) throws -> Bool {
        guard let row = try database.pluck(articles.filter(articleURL == url)) else {
            try parkRemoteItemStatus(
                url: url, isRead: isRead, isBookmarked: isBookmarked, modifiedAt: modifiedAt, syncID: syncID
            )
            return false
        }
        let localModified = (try? row.get(articleStatusModifiedAt)) ?? 0
        guard modifiedAt >= localModified else {
            _ = try? database.run(articles.filter(articleURL == url).update(articleStatusSyncID <- syncID))
            return false
        }
        try database.run(articles.filter(articleURL == url).update(
            articleIsRead <- isRead,
            articleIsBookmarked <- isBookmarked,
            articleStatusModifiedAt <- modifiedAt,
            articleStatusSyncID <- syncID,
            articleStatusDirty <- false
        ))
        if !isBookmarked {
            try removeBookmarkFromAllFolders(articleID: row[articleID])
        }
        return true
    }

    // MARK: - Migration

    /// Backfills dirty flags for every already-read or bookmarked item so a
    /// user upgrading into this version uploads their existing statuses once.
    func migrateItemStatusesForSync() throws {
        let now = Date().timeIntervalSince1970
        let target = articles.filter(articleIsRead == true || articleIsBookmarked == true)
        try database.joinableTransaction {
            try database.run(target.filter(articleStatusModifiedAt == nil).update(articleStatusModifiedAt <- now))
            try database.run(articles.filter(articleStatusModifiedAt != nil).update(articleStatusDirty <- true))
        }
    }

    // MARK: - Cleanup

    func deleteItemsAndQueueStatusDeletions(
        olderThan date: Date?, includeBookmarks: Bool, keeping: Set<Int64>
    ) throws -> [String] {
        var syncIDs: [String] = []
        try writeBatch {
            if let date {
                syncIDs = try uploadedStatusSyncIDs(olderThan: date, includeBookmarks: includeBookmarks, keeping: keeping)
                try deleteArticles(olderThan: date, includeBookmarks: includeBookmarks, keeping: keeping)
            } else {
                syncIDs = try allUploadedStatusSyncIDs(includeBookmarks: includeBookmarks, keeping: keeping)
                try deleteAllArticlesOnly(includeBookmarks: includeBookmarks, keeping: keeping)
            }
            try Task.checkCancellation()
            try insertSyncTombstones(syncIDs: syncIDs)
        }
        return syncIDs
    }

    /// Sync IDs of soon-to-be-deleted items that were uploaded, so the engine
    /// can delete their CloudKit records instead of leaving them orphaned.
    func uploadedStatusSyncIDs(
        olderThan date: Date, includeBookmarks: Bool, keeping: Set<Int64> = []
    ) throws -> [String] {
        let dateClause = articlePublishedDate < date.timeIntervalSince1970 || articlePublishedDate == nil
        var query = articles.filter(dateClause && articleStatusSyncID != nil)
        if !includeBookmarks {
            query = query.filter(articleIsBookmarked == false)
        }
        if !keeping.isEmpty {
            query = query.filter(!Array(keeping).contains(articleID))
        }
        return try database.rows(query.select(articleStatusSyncID)).compactMap { try? $0.get(articleStatusSyncID) }
    }

    func allUploadedStatusSyncIDs(includeBookmarks: Bool, keeping: Set<Int64> = []) throws -> [String] {
        var query = articles.filter(articleStatusSyncID != nil)
        if !includeBookmarks {
            query = query.filter(articleIsBookmarked == false)
        }
        if !keeping.isEmpty {
            query = query.filter(!Array(keeping).contains(articleID))
        }
        return try database.rows(query.select(articleStatusSyncID)).compactMap { try? $0.get(articleStatusSyncID) }
    }
}
