import CloudKit
import Foundation

nonisolated extension CloudSyncEngine {

    struct CachedDownload: Codable {
        let records: [Data]
        let deletions: [String]

        init(records: [CKRecord], deletions: [String]) throws {
            self.records = try records.map {
                try NSKeyedArchiver.archivedData(withRootObject: $0, requiringSecureCoding: true)
            }
            self.deletions = deletions
        }

        func decodedRecords() throws -> [CKRecord] {
            try records.map { data in
                guard let record = try NSKeyedUnarchiver.unarchivedObject(ofClass: CKRecord.self, from: data)
                else { throw CocoaError(.coderReadCorrupt) }
                return record
            }
        }
    }

    @discardableResult
    func replayDownloads() -> Bool {
        downloadLock.withLock {
            do {
                try drainDownloads()
                return !checkpointBlocked
            } catch {
                log("CloudSyncEngine", "Cannot replay cached downloads: \(error)")
                return false
            }
        }
    }

    private func drainDownloads() throws {
        while let cached = try database.oldestDownload() {
            try Task.checkCancellation()
            let batch = try PropertyListDecoder().decode(CachedDownload.self, from: cached.data)
            try applyDownload(records: batch.decodedRecords(), deletions: batch.deletions, cacheKey: cached.key)
        }
        try database.resolvePendingListMembers()
    }

    @discardableResult
    func receiveChanges(records: [CKRecord], deletions: [String]) -> Bool {
        downloadLock.withLock {
            var cacheRemaining = false
            do {
                try drainDownloads()
            } catch {
                cacheRemaining = true
            }
            func receive(_ modifications: [CKRecord], _ removed: [String]) {
                if !cacheRemaining {
                    do {
                        try applyDownload(records: modifications, deletions: removed, cacheKey: nil)
                        return
                    } catch {
                        log("CloudSyncEngine", "Deferring download: \(error)")
                        cacheRemaining = true
                    }
                }
                do {
                    let batch = try CachedDownload(records: modifications, deletions: removed)
                    try database.cacheDownload(PropertyListEncoder().encode(batch))
                } catch {
                    // Keep the previous change token for redelivery on the next launch.
                    checkpointBlocked = true
                    log("CloudSyncEngine", "Cannot cache download: \(error)")
                }
            }
            for chunk in records.chunked(into: 200) { receive(chunk, []) }
            for chunk in deletions.chunked(into: 200) { receive([], chunk) }
            if !cacheRemaining {
                database.prunePendingItemStatuses()
            }
            return !cacheRemaining && !checkpointBlocked
        }
    }

    private func applyDownload(records: [CKRecord], deletions: [String], cacheKey: String?) throws {
        var insertedFeed = false
        var deletedFeeds: [(Feed, [Int64])] = []
        var mergedRecords: [String] = []
        try database.writeBatch {
            let tombstones = Set(try database.allSyncTombstoneIDs())
            for record in records {
                try checkDownloadActive()
                guard !tombstones.contains(record.recordID.recordName) else { continue }
                switch record.recordType {
                case Self.feedRecordType:
                    guard let feed = syncedFeed(from: record) else { continue }
                    let result = try database.applySyncedFeed(feed)
                    if result.inserted { insertedFeed = true }
                    if let uploadID = result.uploadID { mergedRecords.append(uploadID) }
                case Self.itemStatusRecordType:
                    try applyFetchedItemStatus(record)
                case Self.listRecordType:
                    guard let list = syncedList(from: record) else { continue }
                    if case .merged = try database.applySyncedList(list) { mergedRecords.append(list.syncID) }
                case Self.pagePreferenceRecordType:
                    try applyFetchedPagePreference(record)
                default:
                    continue
                }
            }
            for syncID in deletions {
                try checkDownloadActive()
                if let deleted = try applyRemoteDeletion(syncID: syncID) {
                    deletedFeeds.append(deleted)
                }
            }
            if records.contains(where: { $0.recordType == Self.feedRecordType || $0.recordType == Self.listRecordType }) {
                try database.resolvePendingListMembers()
            }
            try archiveSystemFields(of: records)
            if let cacheKey { try database.removeDownload(key: cacheKey) }
        }
        for syncID in mergedRecords { noteFeedChanged(syncID: syncID) }
        for (feed, articleIDs) in deletedFeeds { onRemoteFeedDeleted?(feed, articleIDs) }
        onRemoteChangesApplied?(insertedFeed)
    }

    private func checkDownloadActive() throws {
        if Task.isCancelled || DatabaseSuspensionGate.shared.isClosed { throw CancellationError() }
    }

    private func applyRemoteDeletion(syncID: String) throws -> (Feed, [Int64])? {
        database.setSyncEngineStateData(nil, forKey: Self.archivedRecordKeyPrefix + syncID)
        if Self.isItemStatusID(syncID) {
            try database.removePendingItemStatus(syncID: syncID)
            return nil
        }
        try database.removeSyncTombstone(syncID: syncID)
        if Self.isListID(syncID) {
            _ = try database.deleteList(bySyncID: syncID)
        } else if Self.isPagePreferenceID(syncID) {
            try database.deletePagePreference(syncID: syncID)
        } else {
            try database.removePendingListMembers(feedSyncID: syncID)
            guard let feed = try database.feed(bySyncID: syncID) else { return nil }
            let articleIDs = try database.articleIDs(forFeedID: feed.id)
            try database.deleteFeed(id: feed.id)
            return (feed, articleIDs)
        }
        return nil
    }
}
