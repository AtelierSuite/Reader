import Foundation
@preconcurrency import SQLite

nonisolated extension DatabaseManager {

    private var feedAliases: Table { Table("feed_sync_aliases") }
    private var aliasFeedID: SQLite.Expression<Int64> { SQLite.Expression<Int64>("feed_id") }
    private var aliasSyncID: SQLite.Expression<String> { SQLite.Expression<String>("sync_id") }

    func createFeedAliases() throws {
        try database.run(feedAliases.create(ifNotExists: true) { table in
            table.column(aliasSyncID, primaryKey: true)
            table.column(aliasFeedID)
        })
    }

    func feedIncludingAliases(syncID: String) throws -> Feed? {
        if let direct = try feed(bySyncID: syncID) { return direct }
        guard let alias = try database.pluck(feedAliases.filter(aliasSyncID == syncID)),
              let row = try database.pluck(feeds.filter(feedID == alias[aliasFeedID])) else { return nil }
        return rowToFeed(row)
    }

    func retainAlias(_ syncID: String, forFeedID id: Int64) throws {
        try database.run(feedAliases.insert(or: .replace, aliasSyncID <- syncID, aliasFeedID <- id))
    }

    func removeAliases(forFeedID id: Int64, recordDeletion: Bool) throws -> [String] {
        let aliases = feedAliases.filter(aliasFeedID == id)
        let syncIDs = try database.rows(aliases).map { $0[aliasSyncID] }
        for syncID in syncIDs {
            if recordDeletion { try insertSyncTombstone(syncID: syncID) }
            try removePendingListMembers(feedSyncID: syncID)
        }
        try database.run(aliases.delete())
        return syncIDs
    }
}
