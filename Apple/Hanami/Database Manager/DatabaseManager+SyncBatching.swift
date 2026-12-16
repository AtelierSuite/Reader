import Foundation
@preconcurrency import SQLite

public nonisolated extension DatabaseManager {

    /// Stays under SQLite's bound-parameter limit for `IN (...)` lists.
    private static let lookupChunkSize = 500

    func writeBatch(_ block: () throws -> Void) throws {
        try database.joinableTransaction(block)
    }

    // MARK: - Tombstones

    func insertSyncTombstones(syncIDs: [String], deletedAt: Date = Date()) throws {
        guard !syncIDs.isEmpty else { return }
        let timestamp = deletedAt.timeIntervalSince1970
        try database.joinableTransaction {
            for syncID in syncIDs {
                _ = try database.run(syncTombstones.insert(
                    or: .replace,
                    tombstoneSyncID <- syncID,
                    tombstoneDeletedAt <- timestamp
                ))
            }
        }
    }

    func removeSyncTombstones(syncIDs: [String]) {
        guard !syncIDs.isEmpty else { return }
        _ = try? database.joinableTransaction {
            for chunk in syncIDs.chunked(into: Self.lookupChunkSize) {
                _ = try database.run(syncTombstones.filter(chunk.contains(tombstoneSyncID)).delete())
            }
        }
    }

    func syncTombstoneIDs(withPrefix prefix: String, limit: Int, excluding syncIDs: [String] = []) -> [String] {
        var query = syncTombstones
            .filter(tombstoneSyncID.like(prefix + "%"))
            .order(tombstoneDeletedAt.asc)
            .limit(limit)
        if !syncIDs.isEmpty { query = query.filter(!syncIDs.contains(tombstoneSyncID)) }
        return (try? database.rows(query).map { $0[tombstoneSyncID] }) ?? []
    }

    // MARK: - Engine State

    func removeSyncEngineStateData(forKeys keys: [String]) {
        guard !keys.isEmpty else { return }
        _ = try? database.joinableTransaction {
            for chunk in keys.chunked(into: Self.lookupChunkSize) {
                _ = try database.run(syncState.filter(chunk.contains(syncStateKey)).delete())
            }
        }
    }

    func syncEngineStateData(forKeys keys: [String]) -> [String: Data] {
        var dataByKey: [String: Data] = [:]
        for chunk in keys.chunked(into: Self.lookupChunkSize) {
            guard let rows = try? database.rows(syncState.filter(chunk.contains(syncStateKey))) else { continue }
            for row in rows {
                if let data = try? row.get(syncStateData) {
                    dataByKey[row[syncStateKey]] = data
                }
            }
        }
        return dataByKey
    }

    // MARK: - Item Statuses

    func itemStatuses(byStatusSyncIDs syncIDs: [String]) -> [String: ItemStatusChange] {
        var statuses: [String: ItemStatusChange] = [:]
        for chunk in syncIDs.chunked(into: Self.lookupChunkSize) {
            let query = articles
                .filter(chunk.contains(articleStatusSyncID))
                .select(
                    articleStatusSyncID, articleURL, articleIsRead, articleIsBookmarked, articleStatusModifiedAt
                )
            guard let rows = try? database.rows(query) else { continue }
            for row in rows {
                guard let syncID = try? row.get(articleStatusSyncID) else { continue }
                statuses[syncID] = ItemStatusChange(
                    url: row[articleURL],
                    isRead: row[articleIsRead],
                    isBookmarked: row[articleIsBookmarked],
                    modifiedAt: (try? row.get(articleStatusModifiedAt)) ?? 0
                )
            }
        }
        return statuses
    }
}

nonisolated extension Array {

    func chunked(into size: Int) -> [[Element]] {
        guard size > 0, count > size else { return isEmpty ? [] : [self] }
        return stride(from: 0, to: count, by: size).map { start in
            Array(self[start..<Swift.min(start + size, count)])
        }
    }
}
