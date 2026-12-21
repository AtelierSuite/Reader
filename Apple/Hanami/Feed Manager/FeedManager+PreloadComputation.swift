import Foundation

/// Each preload takes an ID-only query when no rule applies to its feeds, and
/// only loads the text columns that rules match against when one does.
extension FeedManager {

    nonisolated static func computeAllPreloadedEntries(
        database: DatabaseManager,
        muted: Set<Int64>,
        requireUnread: Bool
    ) throws -> [ArticleIDEntry] {
        let rulesByFeed = try readFilterRules(database: database).filter { !muted.contains($0.key) }
        try Task.checkCancellation()
        guard !rulesByFeed.isEmpty else {
            return try database.articleIDEntries(
                excludingFeedIDs: muted,
                requireUnread: requireUnread,
                limit: FeedManager.maximumPreloadedEntries
            )
        }
        let raw = try database.allArticlesList(
            excludingFeedIDs: muted,
            requireUnread: requireUnread,
            limit: FeedManager.maximumPreloadedEntries
        )
        return idEntries(from: applyAllRules(raw, rulesByFeed: rulesByFeed))
    }

    nonisolated static func computeFeedPreloadedEntries(
        database: DatabaseManager,
        feedID: Int64,
        requireUnread: Bool
    ) throws -> [ArticleIDEntry] {
        let rules = try FeedFilterRules(grouped: database.allRules(forFeedID: feedID))
        try Task.checkCancellation()
        guard !rules.isEmpty else {
            return try database.articleIDEntries(feedIDs: [feedID], requireUnread: requireUnread)
        }
        let raw = try database.articlesList(forFeedID: feedID)
        var pool = applyRules(raw, rules: rules)
        if requireUnread {
            pool = pool.filter { !$0.isRead }
        }
        return idEntries(from: pool)
    }

    nonisolated static func computeSectionPreloadedEntries(
        database: DatabaseManager,
        feedIDs: [Int64],
        requireUnread: Bool
    ) throws -> [ArticleIDEntry] {
        guard !feedIDs.isEmpty else { return [] }
        let rulesByFeed = try rules(for: feedIDs, database: database)
        try Task.checkCancellation()
        guard !rulesByFeed.isEmpty else {
            return try database.articleIDEntries(feedIDs: feedIDs, requireUnread: requireUnread)
        }
        let raw = try database.articlesList(
            forFeedIDs: feedIDs,
            limit: Int.max,
            requireUnread: requireUnread
        )
        return idEntries(from: applyAllRules(raw, rulesByFeed: rulesByFeed))
    }

    nonisolated static func computeListPreloadedEntries(
        database: DatabaseManager,
        feedIDs: [Int64],
        listID: Int64,
        requireUnread: Bool
    ) throws -> [ArticleIDEntry] {
        guard !feedIDs.isEmpty else { return [] }
        let rulesByFeed = try rules(for: feedIDs, database: database)
        let listRules = try FeedFilterRules(grouped: database.allListRules(forListID: listID))
        try Task.checkCancellation()
        guard !rulesByFeed.isEmpty || !listRules.isEmpty else {
            return try database.articleIDEntries(feedIDs: feedIDs, requireUnread: requireUnread)
        }
        let raw = try database.articlesList(
            forFeedIDs: feedIDs,
            limit: Int.max,
            requireUnread: requireUnread
        )
        let listed = applyRules(applyAllRules(raw, rulesByFeed: rulesByFeed), rules: listRules)
        return idEntries(from: listed)
    }

    nonisolated static func computeTopicPreloadedEntries(
        database: DatabaseManager,
        topic: String,
        muted: Set<Int64>,
        requireUnread: Bool
    ) throws -> [ArticleIDEntry] {
        let ids = try database.articleIDs(
            forEntity: topic,
            types: ["organization", "place"]
        )
        guard !ids.isEmpty else { return [] }
        let rulesByFeed = try readFilterRules(database: database).filter { !muted.contains($0.key) }
        try Task.checkCancellation()
        guard !rulesByFeed.isEmpty else {
            return try database.articleIDEntries(
                ids: ids,
                excludingFeedIDs: muted,
                requireUnread: requireUnread,
                includingExternal: true
            )
        }
        let raw = try database.articlesList(withIDs: ids)
        var pool = applyAllRules(raw, rulesByFeed: rulesByFeed)
        if !muted.isEmpty {
            pool = pool.filter { !muted.contains($0.feedID) }
        }
        if requireUnread {
            pool = pool.filter { !$0.isRead }
        }
        return idEntries(from: pool)
    }

    private nonisolated static func rules(
        for feedIDs: [Int64],
        database: DatabaseManager
    ) throws -> [Int64: FeedFilterRules] {
        let feedIDSet = Set(feedIDs)
        return try readFilterRules(database: database).filter { feedIDSet.contains($0.key) }
    }

    private nonisolated static func idEntries(from articles: [Article]) -> [ArticleIDEntry] {
        articles.compactMap { article in
            guard let date = article.publishedDate else { return nil }
            return ArticleIDEntry(id: article.id, publishedDate: date)
        }
    }
}
