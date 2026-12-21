import Foundation
@preconcurrency import SQLite

nonisolated extension DatabaseManager {

    var needsSync: SQLite.Expression<Bool> { SQLite.Expression<Bool>("needs_sync") }

    func migratePendingUploads() throws {
        if try !columnNames(ofTable: "feeds").contains("needs_sync") {
            try database.run(feeds.addColumn(needsSync, defaultValue: false))
        }
        if try !columnNames(ofTable: "lists").contains("needs_sync") {
            try database.run(lists.addColumn(needsSync, defaultValue: false))
        }
    }

    func pendingUploadIDs() throws -> [String] {
        let pendingFeeds = try database.rows(feeds.filter(needsSync).select(feedSyncID))
        let pendingLists = try database.rows(lists.filter(needsSync).select(listSyncID))
        return pendingFeeds.compactMap { $0[feedSyncID] } + pendingLists.compactMap { $0[listSyncID] }
    }

    func deferUploads(_ syncIDs: [String]) throws {
        try database.joinableTransaction {
            for syncID in syncIDs {
                if syncID.hasPrefix(Self.pagePreferenceSyncIDPrefix) {
                    try database.run(pagePreferences.filter(pagePreferenceSyncID == syncID).update(pagePreferenceNeedsSync <- true))
                } else if syncID.hasPrefix(Self.listSyncIDPrefix) {
                    try database.run(lists.filter(listSyncID == syncID).update(needsSync <- true))
                } else {
                    try database.run(feeds.filter(feedSyncID == syncID).update(needsSync <- true))
                }
            }
        }
    }

    func acknowledgeUpload(syncID: String, modifiedAt: Date?) throws -> Bool {
        let timestamp = modifiedAt?.timeIntervalSince1970
        if syncID.hasPrefix(CloudSyncEngine.itemStatusIDPrefix) {
            let target = articles.filter(articleStatusSyncID == syncID)
            try database.run(target.filter(articleStatusModifiedAt == timestamp).update(articleStatusDirty <- false))
            return try database.pluck(target.filter(articleStatusDirty).select(articleID)) != nil
        }
        if syncID.hasPrefix(Self.pagePreferenceSyncIDPrefix), let timestamp {
            let target = pagePreferences.filter(pagePreferenceSyncID == syncID)
            try database.run(target.filter(pagePreferenceUserModifiedAt == timestamp).update(pagePreferenceNeedsSync <- false))
            return try database.pluck(target.filter(pagePreferenceNeedsSync)) != nil
        }
        if syncID.hasPrefix(Self.listSyncIDPrefix) {
            let target = lists.filter(listSyncID == syncID)
            try database.run(target.update(listAwaitsFirstSync <- false))
            try database.run(target.filter(listUserModifiedAt == timestamp).update(needsSync <- false))
            return try database.pluck(target.filter(needsSync)) != nil
        }
        let target = feeds.filter(feedSyncID == syncID)
        try database.run(target.filter(feedUserModifiedAt == timestamp).update(needsSync <- false))
        return try database.pluck(target.filter(needsSync)) != nil
    }
}
