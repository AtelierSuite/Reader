import Foundation
@preconcurrency import SQLite

nonisolated extension DatabaseManager {

    /// Building these reads every row of a large library once, so it is kept off the launch path.
    func schedulePerformanceIndexCreation() {
        Task.detached(priority: .utility) { [self] in
            createPerformanceIndexes()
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
            CREATE INDEX IF NOT EXISTS idx_nlp_entities_type_lower_name
            ON nlp_entities (type, LOWER(name))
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
