import Foundation
@preconcurrency import SQLite

public nonisolated struct SyncedFeed: Sendable {
    public var syncID: String
    public var url: String
    public var title: String
    public var siteURL: String
    public var feedDescription: String
    public var iconURL: String?
    public var category: String?
    public var isPodcast: Bool
    public var isMuted: Bool
    public var isTitleCustomized: Bool
    public var notifiesNewContent: Bool
    public var userModifiedAt: Date?
    public var settings: FeedSyncedSettings?

    public init(syncID: String, url: String, title: String, siteURL: String,
                feedDescription: String, iconURL: String?, category: String?,
                isPodcast: Bool, isMuted: Bool, isTitleCustomized: Bool,
                notifiesNewContent: Bool, userModifiedAt: Date?,
                settings: FeedSyncedSettings? = nil) {
        self.syncID = syncID
        self.url = url
        self.title = title
        self.siteURL = siteURL
        self.feedDescription = feedDescription
        self.iconURL = iconURL
        self.category = category
        self.isPodcast = isPodcast
        self.isMuted = isMuted
        self.isTitleCustomized = isTitleCustomized
        self.notifiesNewContent = notifiesNewContent
        self.userModifiedAt = userModifiedAt
        self.settings = settings
    }
}

public nonisolated extension DatabaseManager {

    // MARK: - Table Creation

    /// Adds the sync columns before creating the unique index so that
    /// existing databases upgrade safely even when the version-gated
    /// `fixup()` has not run yet.
    func createSyncTables() throws {
        _ = try? database.run(feeds.addColumn(feedSyncID))
        _ = try? database.run(feeds.addColumn(feedUserModifiedAt))
        try database.run(syncTombstones.create(ifNotExists: true) { table in
            table.column(tombstoneSyncID, primaryKey: true)
            table.column(tombstoneDeletedAt)
        })
        try database.run(syncState.create(ifNotExists: true) { table in
            table.column(syncStateKey, primaryKey: true)
            table.column(syncStateData)
        })
        _ = try? database.run(feeds.createIndex(feedSyncID, unique: true, ifNotExists: true))
        _ = try? database.run(articles.addColumn(articleStatusModifiedAt))
        _ = try? database.run(articles.addColumn(articleStatusSyncID))
        _ = try? database.run(articles.addColumn(articleStatusDirty, defaultValue: false))
        _ = try? database.run(articles.createIndex(articleStatusDirty, ifNotExists: true))
        _ = try? database.run(articles.createIndex(articleStatusSyncID, ifNotExists: true))
        try createPendingItemStatusesTable()
    }

    // MARK: - Feed Sync Metadata

    func feed(bySyncID syncID: String) throws -> Feed? {
        guard let row = try database.pluck(feeds.filter(feedSyncID == syncID)) else { return nil }
        return rowToFeed(row)
    }

    func setFeedSyncID(feedID id: Int64, syncID: String) throws {
        let target = feeds.filter(feedID == id)
        try database.run(target.update(feedSyncID <- syncID))
    }

    func setFeedUserModifiedAt(feedID id: Int64, date: Date) throws {
        let target = feeds.filter(feedID == id)
        try database.run(target.update(feedUserModifiedAt <- date.timeIntervalSince1970, needsSync <- true))
    }

    func feedUserModifiedAt(syncID: String) -> Date? {
        (try? readFeedUserModifiedAt(syncID: syncID))
    }

    func readFeedUserModifiedAt(syncID: String) throws -> Date? {
        guard let row = try database.pluck(feeds.filter(feedSyncID == syncID)),
              let timestamp = try row.get(feedUserModifiedAt) else { return nil }
        return Date(timeIntervalSince1970: timestamp)
    }

    func backfillFeedSyncIDs() throws -> [String] {
        let rowsWithoutSyncID = try database.rows(feeds.filter(feedSyncID == nil))
        var assignedSyncIDs: [String] = []
        for row in rowsWithoutSyncID {
            let newSyncID = UUID().uuidString
            let target = feeds.filter(feedID == row[feedID])
            try database.run(target.update(feedSyncID <- newSyncID))
            assignedSyncIDs.append(newSyncID)
        }
        return assignedSyncIDs
    }

    func allFeedSyncIDs() throws -> [String] {
        try database.rows(feeds.select(feedSyncID)).compactMap { row in
            try? row.get(feedSyncID)
        }
    }

    // MARK: - Applying Remote Records

    /// Devices that followed the same URL independently must agree on one ID
    /// regardless of fetch order. Keep the other ID for existing list records.
    @discardableResult
    func applySyncedFeed(_ synced: SyncedFeed) throws -> (feedID: Int64, inserted: Bool, uploadID: String?) {
        if let existing = try feedIncludingAliases(syncID: synced.syncID) ?? feed(byURL: synced.url) {
            guard let previousID = existing.syncID, previousID != synced.syncID else {
                if existing.syncID == nil { try setFeedSyncID(feedID: existing.id, syncID: synced.syncID) }
                try updateFeedFromSync(feedID: existing.id, synced: synced)
                return (existing.id, false, nil)
            }
            let canonicalID = min(previousID, synced.syncID)
            let localDate = try readFeedUserModifiedAt(syncID: previousID) ?? .distantPast
            let remoteDate = synced.userModifiedAt ?? .distantPast
            let preferRemote = remoteDate > localDate || (remoteDate == localDate && canonicalID == synced.syncID)
            let upload = preferRemote ? canonicalID != synced.syncID : canonicalID != previousID
            try database.joinableTransaction {
                try retainAlias(max(previousID, synced.syncID), forFeedID: existing.id)
                if canonicalID != previousID { try setFeedSyncID(feedID: existing.id, syncID: canonicalID) }
                if preferRemote {
                    var merged = synced
                    merged.syncID = canonicalID
                    try updateFeedFromSync(feedID: existing.id, synced: merged)
                }
                if upload {
                    try database.run(feeds.filter(feedID == existing.id).update(needsSync <- true))
                }
            }
            return (existing.id, false, upload ? canonicalID : nil)
        }
        let insertedID = try database.run(feeds.insert(
            needsSync <- false,
            feedTitle <- synced.title,
            feedURL <- synced.url,
            feedSiteURL <- synced.siteURL,
            feedDescription <- synced.feedDescription,
            feedIconURL <- synced.iconURL,
            feedCategory <- synced.category,
            feedIsPodcast <- synced.isPodcast,
            feedIsMuted <- synced.isMuted,
            feedIsTitleCustomized <- synced.isTitleCustomized,
            feedNotifiesNewContent <- synced.notifiesNewContent,
            feedSyncID <- synced.syncID,
            feedUserModifiedAt <- synced.userModifiedAt?.timeIntervalSince1970
        ))
        try synced.settings?.apply(toFeedID: insertedID, database: self)
        return (insertedID, true, nil)
    }

    /// Skips the update when the local row has a newer user edit; the pending
    /// local change will win the conflict when it is sent to CloudKit.
    private func updateFeedFromSync(feedID id: Int64, synced: SyncedFeed) throws {
        if let localModifiedAt = try readFeedUserModifiedAt(syncID: synced.syncID),
           localModifiedAt > (synced.userModifiedAt ?? .distantPast) {
            return
        }
        let target = feeds.filter(feedID == id)
        var changes: [Setter] = [
            needsSync <- false,
            feedTitle <- synced.title,
            feedSiteURL <- synced.siteURL,
            feedDescription <- synced.feedDescription,
            feedIconURL <- synced.iconURL,
            feedCategory <- synced.category,
            feedIsPodcast <- synced.isPodcast,
            feedIsMuted <- synced.isMuted,
            feedIsTitleCustomized <- synced.isTitleCustomized,
            feedNotifiesNewContent <- synced.notifiesNewContent,
            feedUserModifiedAt <- synced.userModifiedAt?.timeIntervalSince1970
        ]
        // The URL is unique, so taking one another feed holds would fail every later download.
        let urlBelongsToAnotherFeed = try database.pluck(feeds.filter(feedURL == synced.url && feedID != id)) != nil
        if !urlBelongsToAnotherFeed {
            changes.append(feedURL <- synced.url)
        }
        try database.run(target.update(changes))
        try synced.settings?.apply(toFeedID: id, database: self)
    }

    // MARK: - Tombstones

    func insertSyncTombstone(syncID: String, deletedAt: Date = Date()) throws {
        try database.run(syncTombstones.insert(
            or: .replace,
            tombstoneSyncID <- syncID,
            tombstoneDeletedAt <- deletedAt.timeIntervalSince1970
        ))
    }

    func hasSyncTombstone(syncID: String) -> Bool {
        (try? readHasSyncTombstone(syncID: syncID)) ?? false
    }

    func readHasSyncTombstone(syncID: String) throws -> Bool {
        (try database.pluck(syncTombstones.filter(tombstoneSyncID == syncID))) != nil
    }

    func removeSyncTombstone(syncID: String) throws {
        try database.run(syncTombstones.filter(tombstoneSyncID == syncID).delete())
    }

    func removeAllSyncTombstones() throws {
        try database.run(syncTombstones.delete())
    }

    /// Feed, list and page tombstones. Item status deletions are queued in the
    /// same table but drained separately, a chunk at a time.
    func allSyncTombstoneIDs() throws -> [String] {
        let query = syncTombstones.filter(!tombstoneSyncID.like(CloudSyncEngine.itemStatusIDPrefix + "%"))
        return try database.rows(query).map { row in
            row[tombstoneSyncID]
        }
    }

    // MARK: - Engine State

    func clearSyncEngineState() {
        _ = try? database.run(syncState.delete())
    }

    func syncEngineStateData(forKey key: String) -> Data? {
        (try? readSyncEngineStateData(forKey: key))
    }

    func readSyncEngineStateData(forKey key: String) throws -> Data? {
        guard let row = try database.pluck(syncState.filter(syncStateKey == key)) else { return nil }
        return try row.get(syncStateData)
    }

    func setSyncEngineStateData(_ entries: [(key: String, data: Data)]) throws {
        guard !entries.isEmpty else { return }
        try database.joinableTransaction {
            for entry in entries {
                _ = try database.run(syncState.insert(
                    or: .replace,
                    syncStateKey <- entry.key,
                    syncStateData <- entry.data
                ))
            }
        }
    }

    func setSyncEngineStateData(_ data: Data?, forKey key: String) {
        if let data {
            _ = try? database.run(syncState.insert(
                or: .replace,
                syncStateKey <- key,
                syncStateData <- data
            ))
        } else {
            _ = try? database.run(syncState.filter(syncStateKey == key).delete())
        }
    }
}
