import Foundation
@preconcurrency import SQLite

nonisolated extension DatabaseManager {

    func cacheDownload(_ data: Data) throws {
        try database.run(syncState.insert(
            syncStateKey <- "download." + UUID().uuidString,
            syncStateData <- data
        ))
    }

    func oldestDownload() throws -> (key: String, data: Data)? {
        let query = syncState.filter(syncStateKey.glob("download.*"))
            .order(SQLite.Expression<Int64>("rowid").asc)
        guard let row = try database.pluck(query) else { return nil }
        return (row[syncStateKey], row[syncStateData])
    }

    func removeDownload(key: String) throws {
        try database.run(syncState.filter(syncStateKey == key).delete())
    }
}
