import Foundation
@preconcurrency import SQLite

/// Dedicated connection for image blobs: multi-megabyte reads/writes during
/// scrolling would otherwise serialize main-thread article queries on the
/// shared connection's mutex. WAL mode allows the concurrent reader/writer
/// pair, and lazy creation keeps it pointing at the restored file when an
/// onboarding restore swaps the database before any image is loaded.
private nonisolated(unsafe) let imageCacheConnection: Connection? = {
    guard let connection = try? Connection(DatabaseManager.databasePath) else { return nil }
    _ = try? connection.run("PRAGMA journal_mode = WAL")
    _ = try? connection.run("PRAGMA synchronous = NORMAL")
    connection.busyTimeout = 5.0
    DatabaseManager.applyDataProtection(atPath: DatabaseManager.databasePath)
    DatabaseSuspensionGate.shared.register(connection)
    return connection
}()

public nonisolated extension DatabaseManager {

    private var imageDatabase: Connection {
        imageCacheConnection ?? database
    }

    // MARK: - Image Cache

    func cachedImageData(for url: String) throws -> Data? {
        guard let row = try imageDatabase.pluck(imageCache.filter(imageCacheURL == url)) else { return nil }
        return row[imageCacheData]
    }

    /// Byte size of a cached BLOB without materializing it, so callers under a
    /// tight memory budget can skip oversized sources before decoding.
    func cachedImageByteCount(for url: String) -> Int? {
        let lengthExpression = SQLite.Expression<Int?>(literal: "length(\"data\")")
        guard let row = try? imageDatabase.pluck(
            imageCache.select(lengthExpression).filter(imageCacheURL == url)
        ) else { return nil }
        return row[lengthExpression]
    }

    /// Cheap existence check that avoids loading the full BLOB.
    func isImageCached(for url: String) -> Bool {
        guard let row = try? imageDatabase.pluck(
            imageCache.select(imageCacheURL).filter(imageCacheURL == url)
        ) else { return false }
        return row[imageCacheURL] == url
    }

    func cachedImageURLs(among urls: [String]) -> Set<String> {
        var cached: Set<String> = []
        for chunk in urls.chunked(into: 500) {
            let query = imageCache.select(imageCacheURL).filter(chunk.contains(imageCacheURL))
            guard let rows = try? imageDatabase.rows(query) else { continue }
            for row in rows {
                cached.insert(row[imageCacheURL])
            }
        }
        return cached
    }

    func cacheImageData(_ data: Data, for url: String) throws {
        try imageDatabase.run(imageCache.insert(or: .replace,
            imageCacheURL <- url,
            imageCacheData <- data,
            imageCachedAt <- Date().timeIntervalSince1970
        ))
    }

    func cachedImageURLs(largerThan byteCount: Int, limit: Int) throws -> [String] {
        let lengthExpression = SQLite.Expression<Int>(literal: "length(\"data\")")
        let query = imageCache
            .select(imageCacheURL)
            .filter(lengthExpression > byteCount)
            .limit(limit)
        return try imageDatabase.rows(query).map { $0[imageCacheURL] }
    }

    /// Swaps a blob in place without bumping `cached_at`, so age-based cleanup is unaffected.
    func replaceCachedImageData(_ data: Data, for url: String) throws {
        try imageDatabase.run(imageCache.filter(imageCacheURL == url).update(imageCacheData <- data))
    }

    func clearCachedImageData(for url: String) throws {
        try imageDatabase.run(imageCache.filter(imageCacheURL == url).delete())
    }

    func clearImageCache() throws {
        try imageDatabase.run(imageCache.delete())
    }

    func clearImageCache(olderThan date: Date) throws {
        let target = imageCache.filter(imageCachedAt < date.timeIntervalSince1970)
        try imageDatabase.run(target.delete())
    }

    func imageCacheByteCount() -> Int {
        let sql = "SELECT COALESCE(SUM(LENGTH(data)), 0) FROM image_cache"
        guard let row = try? imageDatabase.rows(sql).first else { return 0 }
        return Int((row[0] as? Int64) ?? 0)
    }

    /// Removes the oldest cached images until the cache fits in `maxBytes`.
    @discardableResult
    func trimImageCache(toMaxBytes maxBytes: Int) throws -> Int {
        var excess = imageCacheByteCount() - maxBytes
        guard excess > 0 else { return 0 }
        let lengthExpression = SQLite.Expression<Int>(literal: "length(\"data\")")
        var removedCount = 0
        while excess > 0 {
            let query = imageCache
                .select(imageCacheURL, lengthExpression)
                .order(imageCachedAt.asc)
                .limit(200)
            var urlsToRemove: [String] = []
            for row in try imageDatabase.rows(query) {
                guard excess > 0 else { break }
                urlsToRemove.append(row[imageCacheURL])
                excess -= row[lengthExpression]
            }
            guard !urlsToRemove.isEmpty else { break }
            try imageDatabase.run(imageCache.filter(urlsToRemove.contains(imageCacheURL)).delete())
            removedCount += urlsToRemove.count
        }
        return removedCount
    }
}
