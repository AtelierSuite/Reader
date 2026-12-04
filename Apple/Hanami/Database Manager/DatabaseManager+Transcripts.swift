import Foundation
@preconcurrency import SQLite

public nonisolated extension DatabaseManager {

    var podcastTranscripts: Table { Table("podcast_transcripts") }
    var podcastTranscriptArticleID: SQLite.Expression<Int64> { SQLite.Expression<Int64>("article_id") }
    var podcastTranscriptSourceURL: SQLite.Expression<String?> { SQLite.Expression<String?>("source_url") }
    var podcastTranscriptSourceType: SQLite.Expression<String?> { SQLite.Expression<String?>("source_type") }
    var podcastTranscriptQueuedAt: SQLite.Expression<Double?> { SQLite.Expression<Double?>("queued_at") }
    var podcastTranscriptSearchText: SQLite.Expression<String?> { SQLite.Expression<String?>("search_text") }

    func createPodcastTranscriptsTable() throws {
        try database.run(podcastTranscripts.create(ifNotExists: true) { table in
            table.column(podcastTranscriptArticleID, primaryKey: true)
            table.column(podcastTranscriptSourceURL)
            table.column(podcastTranscriptSourceType)
            table.column(podcastTranscriptQueuedAt)
            table.column(podcastTranscriptSearchText)
        })
    }

    // MARK: - Transcript Cache

    func cachedTranscript(for articleId: Int64) throws -> [TranscriptSegment]? {
        let query = articles.filter(articleID == articleId).select(articleTranscriptJSON)
        guard let row = try database.pluck(query) else { return nil }
        guard let json = row[articleTranscriptJSON], let data = json.data(using: .utf8) else {
            return nil
        }
        return try? JSONDecoder().decode([TranscriptSegment].self, from: data)
    }

    func hasCachedTranscript(for articleId: Int64) -> Bool {
        let query = articles.filter(articleID == articleId && articleTranscriptJSON != nil)
        return ((try? database.scalar(query.count)) ?? 0) > 0
    }

    func cacheTranscript(_ segments: [TranscriptSegment], for articleId: Int64) throws {
        let data = try JSONEncoder().encode(segments)
        guard let json = String(data: data, encoding: .utf8) else { return }
        let target = articles.filter(articleID == articleId)
        try database.run(target.update(articleTranscriptJSON <- json))
        try storeTranscriptSearchText(segments, for: articleId)
    }

    func clearCachedTranscript(for articleId: Int64) throws {
        let target = articles.filter(articleID == articleId)
        try database.run(target.update(articleTranscriptJSON <- nil))
        try database.run(
            podcastTranscripts.filter(podcastTranscriptArticleID == articleId)
                .update(podcastTranscriptSearchText <- nil)
        )
    }

    func clearAllCachedTranscripts() throws {
        try database.run(articles.filter(articleTranscriptJSON != nil).update(articleTranscriptJSON <- nil))
        try database.run(podcastTranscripts.update(podcastTranscriptSearchText <- nil))
    }

    // MARK: - Transcript Search

    func articleIDs(withTranscriptMatching pattern: String, limit: Int) throws -> [Int64] {
        let query = podcastTranscripts
            .filter(podcastTranscriptSearchText.like(pattern))
            .select(podcastTranscriptArticleID)
            .limit(limit)
        return try readDatabase.rows(query).map { $0[podcastTranscriptArticleID] }
    }

    /// Transcripts stored before they became searchable get their search text here.
    func backfillTranscriptSearchText() {
        let searchableIDs = Set((try? articleIDs(withTranscriptMatching: "%", limit: .max)) ?? [])
        let query = articles
            .filter(articleTranscriptJSON != nil)
            .select(articleID, articleTranscriptJSON)
        guard let rows = try? database.rows(query) else { return }
        for row in rows where !searchableIDs.contains(row[articleID]) {
            guard let data = row[articleTranscriptJSON]?.data(using: .utf8),
                  let segments = try? JSONDecoder().decode([TranscriptSegment].self, from: data) else { continue }
            try? storeTranscriptSearchText(segments, for: row[articleID])
        }
    }

    private func storeTranscriptSearchText(_ segments: [TranscriptSegment], for articleId: Int64) throws {
        let searchText = segments.map(\.text).joined(separator: " ")
        try database.run(podcastTranscripts.upsert(
            podcastTranscriptArticleID <- articleId,
            podcastTranscriptSearchText <- searchText,
            onConflictOf: podcastTranscriptArticleID,
            set: [podcastTranscriptSearchText <- searchText]
        ))
    }

    // MARK: - Transcription Queue

    func queueTranscription(for articleId: Int64) throws {
        try database.run(podcastTranscripts.upsert(
            podcastTranscriptArticleID <- articleId,
            podcastTranscriptQueuedAt <- Date().timeIntervalSince1970,
            onConflictOf: podcastTranscriptArticleID,
            set: [podcastTranscriptQueuedAt <- Date().timeIntervalSince1970]
        ))
    }

    func unqueueTranscription(for articleId: Int64) throws {
        let target = podcastTranscripts.filter(podcastTranscriptArticleID == articleId)
        try database.run(target.update(podcastTranscriptQueuedAt <- nil))
    }

    func unqueueAllTranscriptions() throws {
        try database.run(podcastTranscripts.update(podcastTranscriptQueuedAt <- nil))
    }

    func queuedTranscriptionArticleIDs() throws -> [Int64] {
        let query = podcastTranscripts
            .filter(podcastTranscriptQueuedAt != nil)
            .order(podcastTranscriptQueuedAt.asc)
            .select(podcastTranscriptArticleID)
        return try database.rows(query).map { $0[podcastTranscriptArticleID] }
    }

    // MARK: - Publisher Transcripts

    /// Keyed by article URL. Only links that are new or changed are written.
    func recordPublisherTranscripts(_ links: [String: PublisherTranscriptLink], forFeedID feedId: Int64) throws {
        guard !links.isEmpty else { return }
        let knownRows = try database.rows(
            """
            SELECT a.url, t.source_url FROM articles a
            JOIN podcast_transcripts t ON t.article_id = a.id
            WHERE a.feed_id = ? AND t.source_url IS NOT NULL
            """,
            feedId
        )
        var knownLinks: [String: String] = [:]
        for row in knownRows {
            if let url = row[0] as? String, let sourceURL = row[1] as? String {
                knownLinks[url] = sourceURL
            }
        }
        let changedLinks = links.filter { knownLinks[$0.key] != $0.value.url }
        guard !changedLinks.isEmpty else { return }
        try database.transaction {
            for (url, link) in changedLinks {
                try database.run(
                    """
                    INSERT INTO podcast_transcripts (article_id, source_url, source_type)
                    SELECT id, ?, ? FROM articles WHERE feed_id = ? AND url = ?
                    ON CONFLICT(article_id) DO UPDATE SET
                        source_url = excluded.source_url, source_type = excluded.source_type
                    """,
                    link.url, link.type, feedId, url
                )
            }
        }
    }

    func publisherTranscriptLink(for articleId: Int64) throws -> PublisherTranscriptLink? {
        let query = podcastTranscripts.filter(podcastTranscriptArticleID == articleId)
        guard let row = try database.pluck(query), let url = row[podcastTranscriptSourceURL] else {
            return nil
        }
        return PublisherTranscriptLink(url: url, type: row[podcastTranscriptSourceType] ?? "")
    }
}
