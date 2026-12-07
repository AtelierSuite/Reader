import Foundation
@preconcurrency import SQLite

nonisolated extension DatabaseManager {

    func loadFeedPulse(feeds feedList: [Feed], sinceTimestamp: Double?) throws -> AnalyticsFeedPulse {
        let feedsByID = Dictionary(uniqueKeysWithValues: feedList.map { ($0.id, $0) })
        let now = Date()
        let quietThreshold = now.addingTimeInterval(-60 * 86_400).timeIntervalSince1970

        let sql: String
        let bindings: [Binding?]
        if let sinceTimestamp {
            sql = """
                SELECT
                    feed_id,
                    COUNT(*) AS published_count,
                    COALESCE(SUM(CASE WHEN COALESCE(first_opened_at, last_accessed) IS NOT NULL THEN 1 ELSE 0 END), 0) AS opened_count
                FROM articles
                WHERE published_date >= ?
                GROUP BY feed_id
                """
            bindings = [sinceTimestamp]
        } else {
            sql = """
                SELECT
                    feed_id,
                    COUNT(*) AS published_count,
                    COALESCE(SUM(CASE WHEN COALESCE(first_opened_at, last_accessed) IS NOT NULL THEN 1 ELSE 0 END), 0) AS opened_count
                FROM articles
                GROUP BY feed_id
                """
            bindings = []
        }

        var engagements: [AnalyticsFeedEngagement] = []
        for row in try readDatabase.rows(sql, bindings) {
            guard let feedIDValue = row[0] as? Int64,
                  let feed = feedsByID[feedIDValue] else { continue }
            let publishedCount = analyticsIntValue(row[1])
            let openedCount = analyticsIntValue(row[2])
            engagements.append(AnalyticsFeedEngagement(
                feedID: feedIDValue,
                title: feed.title,
                openedCount: openedCount,
                publishedCount: publishedCount
            ))
        }

        let cantMissFeeds = Array(
            engagements
                .filter { $0.publishedCount >= 3 && $0.openedCount > 0 }
                .sorted { first, second in
                    if first.openRate != second.openRate {
                        return first.openRate > second.openRate
                    }
                    return first.openedCount > second.openedCount
                }
                .prefix(5)
        )

        let noiseMakers = Array(
            engagements
                .filter { $0.publishedCount >= 10 && $0.openRate <= 0.1 }
                .sorted { first, second in
                    if first.openRate != second.openRate {
                        return first.openRate < second.openRate
                    }
                    return first.publishedCount > second.publishedCount
                }
                .prefix(5)
        )

        let quietSQL = """
            SELECT feed_id, MAX(published_date) AS latest_published
            FROM articles
            WHERE published_date IS NOT NULL AND published_date > 0
            GROUP BY feed_id
            HAVING latest_published < ?
            ORDER BY latest_published ASC
            LIMIT 10
            """
        var quietFeeds: [AnalyticsQuietFeed] = []
        for row in try readDatabase.rows(quietSQL, [quietThreshold]) {
            guard let feedIDValue = row[0] as? Int64,
                  let feed = feedsByID[feedIDValue],
                  !feed.isMuted,
                  let latestTimestamp = row[1] as? Double else { continue }
            let latestDate = Date(timeIntervalSince1970: latestTimestamp)
            let silentDays = max(60, Calendar.current.dateComponents([.day], from: latestDate, to: now).day ?? 60)
            quietFeeds.append(AnalyticsQuietFeed(
                feedID: feedIDValue,
                title: feed.title,
                lastPublishedDate: latestDate,
                silentDays: silentDays
            ))
            if quietFeeds.count >= 5 { break }
        }

        return AnalyticsFeedPulse(
            cantMissFeeds: cantMissFeeds,
            noiseMakers: noiseMakers,
            quietFeeds: quietFeeds
        )
    }

    func loadAnalyticsRecords(feeds feedList: [Feed], sinceTimestamp: Double?) throws -> AnalyticsRecords {
        let feedsByID = Dictionary(uniqueKeysWithValues: feedList.map { ($0.id, $0) })
        let rangeClause = sinceTimestamp != nil ? "AND COALESCE(first_opened_at, last_accessed) >= ?" : ""
        let rangeBindings: [Binding?] = sinceTimestamp.map { [$0] } ?? []

        let fastestSQL = """
            SELECT id, feed_id, title, CAST(COALESCE(first_opened_at, last_accessed) - published_date AS INTEGER) AS delay_seconds
            FROM articles
            WHERE COALESCE(first_opened_at, last_accessed) IS NOT NULL
              AND published_date IS NOT NULL
              AND published_date > 0
              AND (COALESCE(first_opened_at, last_accessed) - published_date) BETWEEN 1 AND 86400
              \(rangeClause)
            ORDER BY delay_seconds ASC
            LIMIT 1
            """
        var fastestClick: AnalyticsFastestClick?
        for row in try readDatabase.rows(fastestSQL, rangeBindings) {
            guard let articleIDValue = row[0] as? Int64,
                  let feedIDValue = row[1] as? Int64,
                  let title = row[2] as? String else { continue }
            let feedTitle = feedsByID[feedIDValue]?.title ?? ""
            fastestClick = AnalyticsFastestClick(
                articleID: articleIDValue,
                title: title,
                feedTitle: feedTitle,
                delaySeconds: analyticsIntValue(row[3])
            )
        }

        let rereadSQL = """
            SELECT id, feed_id, title, open_count
            FROM articles
            WHERE open_count > 1
              \(rangeClause)
            ORDER BY open_count DESC, COALESCE(last_accessed, first_opened_at) DESC
            LIMIT 1
            """
        var mostReread: AnalyticsRereadRecord?
        for row in try readDatabase.rows(rereadSQL, rangeBindings) {
            guard let articleIDValue = row[0] as? Int64,
                  let feedIDValue = row[1] as? Int64,
                  let title = row[2] as? String else { continue }
            let feedTitle = feedsByID[feedIDValue]?.title ?? ""
            mostReread = AnalyticsRereadRecord(
                articleID: articleIDValue,
                title: title,
                feedTitle: feedTitle,
                openCount: analyticsIntValue(row[3])
            )
        }

        let throwbackSQL = """
            SELECT id, feed_id, title, CAST((COALESCE(first_opened_at, last_accessed) - published_date) / 86400 AS INTEGER) AS age_days
            FROM articles
            WHERE COALESCE(first_opened_at, last_accessed) IS NOT NULL
              AND published_date IS NOT NULL
              AND published_date > 0
              AND (COALESCE(first_opened_at, last_accessed) - published_date) >= 604800
              \(rangeClause)
            ORDER BY age_days DESC
            LIMIT 1
            """
        var deepestThrowback: AnalyticsThrowbackRecord?
        for row in try readDatabase.rows(throwbackSQL, rangeBindings) {
            guard let articleIDValue = row[0] as? Int64,
                  let feedIDValue = row[1] as? Int64,
                  let title = row[2] as? String else { continue }
            let feedTitle = feedsByID[feedIDValue]?.title ?? ""
            deepestThrowback = AnalyticsThrowbackRecord(
                articleID: articleIDValue,
                title: title,
                feedTitle: feedTitle,
                ageDays: analyticsIntValue(row[3])
            )
        }

        let moodSQL = """
            SELECT COUNT(*), AVG(sentiment_score)
            FROM articles
            WHERE COALESCE(first_opened_at, last_accessed) IS NOT NULL
              AND sentiment_score IS NOT NULL
              \(rangeClause)
            """
        var readingMood: ReadingMood?
        for row in try readDatabase.rows(moodSQL, rangeBindings) {
            let sampleCount = analyticsIntValue(row[0])
            if sampleCount >= 3, let averageScore = row[1] as? Double {
                if averageScore >= 0.15 {
                    readingMood = .upbeat
                } else if averageScore <= -0.15 {
                    readingMood = .intense
                } else {
                    readingMood = .balanced
                }
            }
        }

        return AnalyticsRecords(
            fastestClick: fastestClick,
            mostReread: mostReread,
            deepestThrowback: deepestThrowback,
            readingMood: readingMood
        )
    }

    func loadTopOpenedTopics(sinceTimestamp: Double?, limit: Int = 24) throws -> [AnalyticsTopicWeight] {
        let rangeClause = sinceTimestamp != nil ? "AND COALESCE(article.first_opened_at, article.last_accessed) >= ?" : ""
        var bindings: [Binding?] = []
        if let sinceTimestamp {
            bindings.append(sinceTimestamp)
        }
        bindings.append(limit)

        let sql = """
            SELECT entity.name, entity.type, COUNT(DISTINCT entity.article_id) AS open_count
            FROM nlp_entities entity
            JOIN articles article ON entity.article_id = article.id
            WHERE COALESCE(article.first_opened_at, article.last_accessed) IS NOT NULL
              AND entity.type IN ('organization', 'place', 'person')
              \(rangeClause)
            GROUP BY LOWER(entity.name)
            ORDER BY open_count DESC
            LIMIT ?
            """
        var topics: [AnalyticsTopicWeight] = []
        for row in try readDatabase.rows(sql, bindings) {
            guard let name = row[0] as? String, !name.isEmpty else { continue }
            let entityType = (row[1] as? String) ?? ""
            let count = analyticsIntValue(row[2])
            if count > 0 {
                topics.append(AnalyticsTopicWeight(
                    name: name,
                    count: count,
                    isPerson: entityType == "person"
                ))
            }
        }
        return topics
    }

    func analyticsIntValue(_ binding: Binding?) -> Int {
        if let int64Value = binding as? Int64 {
            return Int(int64Value)
        }
        if let doubleValue = binding as? Double {
            return Int(doubleValue)
        }
        return 0
    }
}
