import CloudKit
import Foundation

nonisolated extension CloudSyncEngine {

    // MARK: - Local → CKRecord

    func record(for feed: Feed) -> CKRecord? {
        guard let syncID = feed.syncID else { return nil }
        let record = archivedRecord(syncID: syncID)
            ?? CKRecord(recordType: Self.feedRecordType, recordID: Self.recordID(for: syncID))
        record["url"] = feed.url
        record["title"] = feed.title
        record["siteURL"] = feed.siteURL
        record["feedDescription"] = feed.feedDescription
        record["iconURL"] = feed.iconURL
        record["category"] = feed.category
        record["isPodcast"] = feed.isPodcast
        record["isMuted"] = feed.isMuted
        record["isTitleCustomized"] = feed.isTitleCustomized
        record["notifiesNewContent"] = feed.notifiesNewContent
        fill(record, with: FeedSyncedSettings.load(feedID: feed.id, database: database))
        record["userModifiedAt"] = database.feedUserModifiedAt(syncID: syncID)
        return record
    }

    private func fill(_ record: CKRecord, with settings: FeedSyncedSettings) {
        for (ruleType, fieldKey) in Self.listRuleFieldKeys {
            record[fieldKey] = settings.rules[ruleType] ?? []
        }
        record["displayStyle"] = settings.displayStyle ?? ""
        record["openMode"] = settings.openMode ?? ""
        record["articleSource"] = settings.articleSource ?? ""
        record["hidesPrereleases"] = settings.hidesPrereleases
        record["contentOverride"] = settings.encodedContentOverride
        record["hasFeedSettings"] = true
    }

    /// Records from versions without feed settings sync carry none, and leave local settings alone.
    func syncedFeedSettings(from record: CKRecord) -> FeedSyncedSettings? {
        guard record["hasFeedSettings"] as? Bool == true else { return nil }
        var rules: [String: [String]] = [:]
        for (ruleType, fieldKey) in Self.listRuleFieldKeys {
            rules[ruleType] = record[fieldKey] as? [String] ?? []
        }
        return FeedSyncedSettings(
            rules: rules,
            displayStyle: Self.nonEmpty(record["displayStyle"] as? String),
            openMode: Self.nonEmpty(record["openMode"] as? String),
            articleSource: Self.nonEmpty(record["articleSource"] as? String),
            hidesPrereleases: record["hidesPrereleases"] as? Bool ?? false,
            contentOverride: FeedSyncedSettings.decodedContentOverride(record["contentOverride"] as? String)
        )
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value, !value.isEmpty else { return nil }
        return value
    }

    struct PrefetchedItemStatuses: Sendable {
        var statuses: [String: ItemStatusChange] = [:]
        var archivedSystemFields: [String: Data] = [:]
        var syncIDs: Set<String> = []
    }

    /// Records past this fall back to single lookups.
    private static let prefetchLimit = 500

    func prefetchItemStatuses(
        for pendingChanges: [CKSyncEngine.PendingRecordZoneChange]
    ) -> PrefetchedItemStatuses {
        var syncIDs: [String] = []
        for change in pendingChanges {
            guard case .saveRecord(let recordID) = change,
                  Self.isItemStatusID(recordID.recordName) else { continue }
            syncIDs.append(recordID.recordName)
            if syncIDs.count == Self.prefetchLimit { break }
        }
        guard !syncIDs.isEmpty else { return PrefetchedItemStatuses() }
        let archivedByKey = database.syncEngineStateData(
            forKeys: syncIDs.map { Self.archivedRecordKeyPrefix + $0 }
        )
        var archivedSystemFields: [String: Data] = [:]
        for (key, data) in archivedByKey {
            archivedSystemFields[String(key.dropFirst(Self.archivedRecordKeyPrefix.count))] = data
        }
        return PrefetchedItemStatuses(
            statuses: database.itemStatuses(byStatusSyncIDs: syncIDs),
            archivedSystemFields: archivedSystemFields,
            syncIDs: Set(syncIDs)
        )
    }

    func record(forItemStatusSyncID syncID: String, prefetched: PrefetchedItemStatuses) -> CKRecord? {
        guard prefetched.syncIDs.contains(syncID) else {
            return record(forItemStatusSyncID: syncID)
        }
        guard let status = prefetched.statuses[syncID] else { return nil }
        let record = prefetched.archivedSystemFields[syncID].flatMap(Self.record(fromArchivedSystemFields:))
            ?? CKRecord(recordType: Self.itemStatusRecordType, recordID: Self.recordID(for: syncID))
        return fill(record, with: status)
    }

    func record(forItemStatusSyncID syncID: String) -> CKRecord? {
        guard let status = try? database.itemStatus(byStatusSyncID: syncID) else { return nil }
        let record = archivedRecord(syncID: syncID)
            ?? CKRecord(recordType: Self.itemStatusRecordType, recordID: Self.recordID(for: syncID))
        return fill(record, with: status)
    }

    private func fill(_ record: CKRecord, with status: ItemStatusChange) -> CKRecord {
        record["url"] = status.url
        record["isRead"] = status.isRead
        record["isBookmarked"] = status.isBookmarked
        record["userModifiedAt"] = Date(timeIntervalSince1970: status.modifiedAt)
        return record
    }

    // MARK: - CKRecord → Local

    func syncedFeed(from record: CKRecord) -> SyncedFeed? {
        guard let url = record["url"] as? String, !url.isEmpty else { return nil }
        return SyncedFeed(
            syncID: record.recordID.recordName,
            url: url,
            title: record["title"] as? String ?? url,
            siteURL: record["siteURL"] as? String ?? "",
            feedDescription: record["feedDescription"] as? String ?? "",
            iconURL: record["iconURL"] as? String,
            category: record["category"] as? String,
            isPodcast: record["isPodcast"] as? Bool ?? false,
            isMuted: record["isMuted"] as? Bool ?? false,
            isTitleCustomized: record["isTitleCustomized"] as? Bool ?? false,
            notifiesNewContent: record["notifiesNewContent"] as? Bool ?? false,
            userModifiedAt: record["userModifiedAt"] as? Date,
            settings: syncedFeedSettings(from: record)
        )
    }

    // MARK: - Applying Fetched Changes

    /// Small enough that one transaction never holds the write connection for long.
    private static var applyChunkSize: Int { 200 }

    func applyFetchedRecordZoneChanges(_ changes: CKSyncEngine.Event.FetchedRecordZoneChanges) {
        var insertedNewFeeds = false
        var appliedAnything = false
        archiveSystemFields(of: changes.modifications.map(\.record))
        let tombstoneIDs = Set((try? database.allSyncTombstoneIDs()) ?? [])
        for chunk in changes.modifications.chunked(into: Self.applyChunkSize) {
            guard !Task.isCancelled, !DatabaseSuspensionGate.shared.isClosed else { break }
            try? database.writeBatch {
                for modification in chunk {
                    if Task.isCancelled || DatabaseSuspensionGate.shared.isClosed {
                        throw CancellationError()
                    }
                    switch modification.record.recordType {
                    case Self.feedRecordType:
                        if applyFetchedRecord(modification.record, tombstoneIDs: tombstoneIDs) {
                            insertedNewFeeds = true
                        }
                        appliedAnything = true
                    case Self.itemStatusRecordType:
                        applyFetchedItemStatus(modification.record)
                        appliedAnything = true
                    case Self.listRecordType:
                        applyFetchedList(modification.record, tombstoneIDs: tombstoneIDs)
                        appliedAnything = true
                    case Self.pagePreferenceRecordType:
                        applyFetchedPagePreference(modification.record)
                        appliedAnything = true
                    default:
                        break
                    }
                }
            }
        }
        for chunk in changes.deletions.chunked(into: Self.applyChunkSize) {
            guard !Task.isCancelled, !DatabaseSuspensionGate.shared.isClosed else { break }
            try? database.writeBatch {
                for deletion in chunk {
                    if Task.isCancelled || DatabaseSuspensionGate.shared.isClosed {
                        throw CancellationError()
                    }
                    applyRemoteDeletion(recordID: deletion.recordID)
                    appliedAnything = true
                }
            }
        }
        if appliedAnything, !Task.isCancelled {
            // Lists can arrive before the feeds they contain, in this batch or an earlier one.
            try? database.resolvePendingListMembers()
            database.prunePendingItemStatuses()
            onRemoteChangesApplied?(insertedNewFeeds)
        }
    }

    func applyFetchedItemStatus(_ record: CKRecord) {
        guard let url = record["url"] as? String, !url.isEmpty else { return }
        let modifiedAt = (record["userModifiedAt"] as? Date)?.timeIntervalSince1970 ?? 0
        try? database.applyRemoteItemStatus(
            url: url,
            isRead: record["isRead"] as? Bool ?? false,
            isBookmarked: record["isBookmarked"] as? Bool ?? false,
            modifiedAt: modifiedAt,
            syncID: record.recordID.recordName
        )
    }

    @discardableResult
    func applyFetchedRecord(_ record: CKRecord, tombstoneIDs: Set<String>? = nil) -> Bool {
        guard let synced = syncedFeed(from: record) else { return false }
        // A tombstone means the user deleted this feed locally while the
        // remote edit was in flight; keep the deletion.
        let tombstones = tombstoneIDs ?? Set((try? database.allSyncTombstoneIDs()) ?? [])
        if tombstones.contains(synced.syncID) { return false }
        do {
            let result = try database.applySyncedFeed(synced)
            return result.inserted
        } catch {
            log("CloudSyncEngine", "Failed to apply record \(synced.syncID): \(error)")
            return false
        }
    }

    func applyRemoteDeletion(recordID: CKRecord.ID) {
        let syncID = recordID.recordName
        database.setSyncEngineStateData(nil, forKey: Self.archivedRecordKeyPrefix + syncID)
        // A deleted status record only clears sync bookkeeping (e.g. the other
        // device cleaned up an old item); the local read/bookmark state stays.
        if Self.isItemStatusID(syncID) {
            database.removePendingItemStatus(syncID: syncID)
            return
        }
        if Self.isListID(syncID) {
            applyRemoteListDeletion(syncID: syncID)
            return
        }
        if Self.isPagePreferenceID(syncID) {
            try? database.deletePagePreference(syncID: syncID)
            return
        }
        try? database.removeSyncTombstone(syncID: syncID)
        try? database.removePendingListMembers(feedSyncID: syncID)
        guard let feed = try? database.feed(bySyncID: syncID) else { return }
        if let onRemoteFeedDeleted {
            onRemoteFeedDeleted(feed)
        } else {
            try? database.deleteFeed(id: feed.id)
        }
    }

    // MARK: - System Field Archival

    /// Keeps each record's CloudKit change tag so re-saves don't conflict
    /// with our own previous uploads.
    func archiveSystemFields(of record: CKRecord) {
        database.setSyncEngineStateData(
            archivedSystemFields(of: record),
            forKey: Self.archivedRecordKeyPrefix + record.recordID.recordName
        )
    }

    func archiveSystemFields(of records: [CKRecord]) {
        guard !records.isEmpty else { return }
        database.setSyncEngineStateData(records.map { record in
            (key: Self.archivedRecordKeyPrefix + record.recordID.recordName,
             data: archivedSystemFields(of: record))
        })
    }

    private func archivedSystemFields(of record: CKRecord) -> Data {
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: archiver)
        archiver.finishEncoding()
        return archiver.encodedData
    }

    func archivedRecord(syncID: String) -> CKRecord? {
        database.syncEngineStateData(forKey: Self.archivedRecordKeyPrefix + syncID)
            .flatMap(Self.record(fromArchivedSystemFields:))
    }

    static func record(fromArchivedSystemFields data: Data) -> CKRecord? {
        guard let unarchiver = try? NSKeyedUnarchiver(forReadingFrom: data) else { return nil }
        unarchiver.requiresSecureCoding = true
        return CKRecord(coder: unarchiver)
    }
}
