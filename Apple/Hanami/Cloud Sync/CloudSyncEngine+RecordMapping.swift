import CloudKit
import Foundation

nonisolated extension CloudSyncEngine {

    // MARK: - Local → CKRecord

    func record(for feed: Feed) throws -> CKRecord? {
        guard let syncID = feed.syncID else { return nil }
        let record = try archivedRecord(syncID: syncID)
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
        fill(record, with: try FeedSyncedSettings.load(feedID: feed.id, database: database))
        record["userModifiedAt"] = try database.readFeedUserModifiedAt(syncID: syncID)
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
        record["hidesWatched"] = settings.hidesWatched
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
            hidesWatched: record["hidesWatched"] as? Bool ?? false,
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
    ) throws -> PrefetchedItemStatuses {
        var syncIDs: [String] = []
        for change in pendingChanges {
            guard case .saveRecord(let recordID) = change,
                  Self.isItemStatusID(recordID.recordName) else { continue }
            syncIDs.append(recordID.recordName)
            if syncIDs.count == Self.prefetchLimit { break }
        }
        guard !syncIDs.isEmpty else { return PrefetchedItemStatuses() }
        let archivedByKey = try database.syncEngineStateData(
            forKeys: syncIDs.map { Self.archivedRecordKeyPrefix + $0 }
        )
        var archivedSystemFields: [String: Data] = [:]
        for (key, data) in archivedByKey {
            archivedSystemFields[String(key.dropFirst(Self.archivedRecordKeyPrefix.count))] = data
        }
        return PrefetchedItemStatuses(
            statuses: try database.itemStatuses(byStatusSyncIDs: syncIDs),
            archivedSystemFields: archivedSystemFields,
            syncIDs: Set(syncIDs)
        )
    }

    func record(forItemStatusSyncID syncID: String, prefetched: PrefetchedItemStatuses) throws -> CKRecord? {
        guard prefetched.syncIDs.contains(syncID) else {
            return try record(forItemStatusSyncID: syncID)
        }
        guard let status = prefetched.statuses[syncID] else { return nil }
        let record = prefetched.archivedSystemFields[syncID].flatMap(Self.record(fromArchivedSystemFields:))
            ?? CKRecord(recordType: Self.itemStatusRecordType, recordID: Self.recordID(for: syncID))
        return fill(record, with: status)
    }

    func record(forItemStatusSyncID syncID: String) throws -> CKRecord? {
        guard let status = try database.itemStatus(byStatusSyncID: syncID) else { return nil }
        let record = try archivedRecord(syncID: syncID)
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

    func applyFetchedItemStatus(_ record: CKRecord) throws {
        guard let url = record["url"] as? String, !url.isEmpty else { return }
        let modifiedAt = (record["userModifiedAt"] as? Date)?.timeIntervalSince1970 ?? 0
        try database.applyRemoteItemStatus(
            url: url,
            isRead: record["isRead"] as? Bool ?? false,
            isBookmarked: record["isBookmarked"] as? Bool ?? false,
            modifiedAt: modifiedAt,
            syncID: record.recordID.recordName
        )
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

    func archiveSystemFields(of records: [CKRecord]) throws {
        guard !records.isEmpty else { return }
        try database.setSyncEngineStateData(records.map { record in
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

    func archivedRecord(syncID: String) throws -> CKRecord? {
        try database.readSyncEngineStateData(forKey: Self.archivedRecordKeyPrefix + syncID)
            .flatMap(Self.record(fromArchivedSystemFields:))
    }

    static func record(fromArchivedSystemFields data: Data) -> CKRecord? {
        guard let unarchiver = try? NSKeyedUnarchiver(forReadingFrom: data) else { return nil }
        unarchiver.requiresSecureCoding = true
        return CKRecord(coder: unarchiver)
    }
}
