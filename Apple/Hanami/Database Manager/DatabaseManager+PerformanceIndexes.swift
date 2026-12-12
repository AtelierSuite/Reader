import Foundation
@preconcurrency import SQLite

nonisolated extension DatabaseManager {

    /// Building these reads every row of a large library once, so it is kept off the launch path.
    static let imageCacheMaxBytes = 512 * 1024 * 1024

    func scheduleBackgroundMaintenance() {
        Task.detached(priority: .utility) { [self] in
            await withBackgroundActivity(reason: "database-maintenance") {
                guard !Task.isCancelled else { return }
                self.createPerformanceIndexes()
                guard !Task.isCancelled else { return }
                self.trimImageCacheToLimit()
            }
        }
    }

    public func trimImageCacheToLimit() {
        do {
            let removedCount = try trimImageCache(toMaxBytes: Self.imageCacheMaxBytes)
            if removedCount > 0 {
                log("SQLite", "trimmed \(removedCount) cached images")
            }
        } catch {
            log("SQLite", "image cache trim failed: \(error)")
        }
    }

    private func createPerformanceIndexes() {
        let statements = [
            """
            CREATE INDEX IF NOT EXISTS idx_articles_feed_published
            ON articles (feed_id, published_date DESC)
            """,
            """
            CREATE INDEX IF NOT EXISTS idx_articles_last_accessed
            ON articles (last_accessed DESC) WHERE last_accessed IS NOT NULL
            """,
            """
            CREATE INDEX IF NOT EXISTS idx_articles_first_opened_at
            ON articles (first_opened_at DESC) WHERE first_opened_at IS NOT NULL
            """,
            """
            CREATE INDEX IF NOT EXISTS idx_nlp_entities_type_lower_name
            ON nlp_entities (type, LOWER(name))
            """,
            """
            CREATE INDEX IF NOT EXISTS idx_image_cache_cached_at
            ON image_cache (cached_at)
            """
        ]
        for statement in statements {
            do {
                try database.run(statement)
            } catch {
                log("SQLite", "index creation failed: \(error)")
            }
        }
    }
}
