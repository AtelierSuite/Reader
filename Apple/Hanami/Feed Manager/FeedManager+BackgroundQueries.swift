import Foundation

/// The same queries as the synchronous article lookups, with the SQLite reads
/// and rule filtering run off the main thread.
public extension FeedManager {

    func loadAllArticles(olderLimit: Int) async -> [Article] {
        let database = database
        let muted = mutedFeedIDs
        let articles = await Task.detached(priority: .userInitiated) {
            let startOfToday = Calendar.current.startOfDay(for: Date())
            let today = (try? database.allArticlesList(since: startOfToday)) ?? []
            let rulesByFeed = Self.allFilterRules(database: database)
            let older = Self.visibleArticles(limit: olderLimit) { count in
                (try? database.allArticlesList(before: startOfToday, limit: count)) ?? []
            } filter: { raw in
                Self.applyAllRules(Self.excludingFeeds(raw, muted: muted), rulesByFeed: rulesByFeed)
            }
            return Self.applyAllRules(
                Self.excludingFeeds(today, muted: muted), rulesByFeed: rulesByFeed
            ) + older
        }.value
        return applyContentOverrides(articles)
    }

    func loadArticles(for feed: Feed, limit: Int) async -> [Article] {
        let database = database
        let feedID = feed.id
        let articles = await Task.detached(priority: .userInitiated) {
            Self.visibleArticles(limit: limit) { count in
                (try? database.articlesList(forFeedID: feedID, limit: count)) ?? []
            } filter: { raw in
                Self.applyRules(raw, feedID: feedID, database: database)
            }
        }.value
        return applyContentOverrides(articles, feedID: feedID)
    }

    func loadArticles(for section: FeedSection, limit: Int) async -> [Article] {
        let muted = mutedFeedIDs
        let feedIDs = feeds.filter { $0.feedSection == section && !muted.contains($0.id) }.map(\.id)
        let articles = await Self.loadWidening(feedIDs: feedIDs, limit: limit, database: database) { raw, database in
            Self.applyAllRules(raw, database: database)
        }
        return applyContentOverrides(articles)
    }

    func loadArticles(for list: FeedList, limit: Int) async -> [Article] {
        let muted = mutedFeedIDs
        let feedIDs = Array(feedIDs(for: list).filter { !muted.contains($0) })
        let listID = list.id
        let articles = await Self.loadWidening(feedIDs: feedIDs, limit: limit, database: database) { raw, database in
            Self.applyListRules(Self.applyAllRules(raw, database: database), listID: listID, database: database)
        }
        return applyContentOverrides(articles)
    }

    /// Rules hide some of what the query returns, so it widens until enough is left.
    @concurrent nonisolated private static func loadWidening(
        feedIDs: [Int64],
        limit: Int,
        database: DatabaseManager,
        filter: @Sendable ([Article], DatabaseManager) -> [Article]
    ) async -> [Article] {
        guard !feedIDs.isEmpty else { return [] }
        var fetchLimit = max(limit * 4, 100)
        for _ in 0..<20 {
            let raw = (try? database.articlesList(forFeedIDs: feedIDs, limit: fetchLimit)) ?? []
            let shown = filter(raw, database)
            if shown.count >= limit || raw.count < fetchLimit {
                return Array(shown.prefix(limit))
            }
            fetchLimit *= 2
        }
        let raw = (try? database.articlesList(forFeedIDs: feedIDs, limit: fetchLimit)) ?? []
        return Array(filter(raw, database).prefix(limit))
    }

    nonisolated private static func excludingFeeds(_ articles: [Article], muted: Set<Int64>) -> [Article] {
        muted.isEmpty ? articles : articles.filter { !muted.contains($0.feedID) }
    }
}
