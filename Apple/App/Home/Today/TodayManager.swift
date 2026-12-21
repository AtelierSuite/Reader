import Foundation
import SwiftUI
import Hanami

/// Owns the data shown by `TodayView`
@Observable
final class TodayManager {

    private(set) var entitySections: [DiscoverEntitySection] = []
    private(set) var allTopics: [(name: String, count: Int)] = []
    private(set) var allPeople: [(name: String, count: Int)] = []
    private(set) var bookmarkedArticles: [Article] = []
    private(set) var recentArticles: [Article] = []
    private(set) var recentContentArticles: [Article] = []
    private(set) var unreadPodcastEpisodes: [Article] = []
    private(set) var unreadVideoEpisodes: [Article] = []
    private(set) var hasLoadedInitially: Bool = false

    private var lastLoadedRevision: Int = -1
    @ObservationIgnored private var loadTask: Task<Void, Never>?

    private nonisolated static let recentContentLimit = 6

    /// Reloads only if the feed manager's data revision has advanced since
    /// the last successful load, or if no load has ever completed.
    @MainActor
    func loadIfStale(feedManager: FeedManager, dataRevision: Int, loadEntities: Bool) {
        guard !hasLoadedInitially || dataRevision != lastLoadedRevision else { return }
        load(feedManager: feedManager, dataRevision: dataRevision, loadEntities: loadEntities)
    }

    /// Forces a reload regardless of the data revision (e.g. pull-to-refresh).
    @MainActor
    func load(feedManager: FeedManager, dataRevision: Int, loadEntities: Bool) {
        let feeds = feedManager.feeds
        let mutedFeedIDs = feedManager.mutedFeedIDs
        loadTask?.cancel()
        loadTask = Task { [weak self] in
            await self?.performLoad(
                feedManager: feedManager,
                feeds: feeds,
                mutedFeedIDs: mutedFeedIDs,
                dataRevision: dataRevision,
                loadEntities: loadEntities
            )
        }
    }

    /// `@concurrent` so the queries leave the main actor; under
    /// NonisolatedNonsendingByDefault a plain `nonisolated async` runs on the caller's.
    @concurrent private nonisolated func performLoad(
        feedManager: FeedManager,
        feeds: [Feed],
        mutedFeedIDs: Set<Int64>,
        dataRevision: Int,
        loadEntities: Bool
    ) async {
        let database = DatabaseManager.shared
        guard let (articles, entityData) = await DatabaseManager.retryRead({
            let articles = try Self.loadArticles(database: database, feeds: feeds, mutedFeedIDs: mutedFeedIDs)
            try Task.checkCancellation()
            let entities = loadEntities ? try Self.loadEntityData(database: database) : .empty
            return (articles, entities)
        }), !Task.isCancelled else { return }

        await MainActor.run {
            let overriddenRecentContent = feedManager.applyContentOverrides(articles.recentContent)
            applyLoadedData(
                articles: articles,
                recentContent: overriddenRecentContent,
                entityData: entityData,
                dataRevision: dataRevision
            )
        }
    }

    private nonisolated static func loadArticles(
        database: DatabaseManager,
        feeds: [Feed],
        mutedFeedIDs: Set<Int64>
    ) throws -> TodayArticleData {
        let podcastFeedIDs = feeds.filter { $0.isPodcast }.map { $0.id }
        let videoFeedIDs = feeds
            .filter { $0.isYouTubeFeed || $0.isVimeoFeed }
            .map { $0.id }
        return TodayArticleData(
            recent: try database.recentlyAccessedArticles(),
            recentContent: try Self.loadRecentContent(
                database: database,
                mutedFeedIDs: mutedFeedIDs,
                limit: Self.recentContentLimit
            ),
            bookmarks: try database.bookmarkedArticles(),
            podcastEpisodes: try database.articlesList(
                forFeedIDs: podcastFeedIDs,
                limit: 20,
                requireUnread: true
            ),
            videoEpisodes: try database.articlesList(
                forFeedIDs: videoFeedIDs,
                limit: 20,
                requireUnread: true
            )
        )
    }

    private nonisolated static func loadRecentContent(
        database: DatabaseManager,
        mutedFeedIDs: Set<Int64>,
        limit: Int
    ) throws -> [Article] {
        let rulesByFeed = try FeedManager.readFilterRules(database: database)
        var fetchLimit = max(limit * 4, 100)
        let maxIterations = 20
        var latestFallback: [Article] = []
        for iteration in 0..<maxIterations {
            try Task.checkCancellation()
            var allArticles = try database.allArticlesList(limit: fetchLimit)
            let fetchedCount = allArticles.count
            if !mutedFeedIDs.isEmpty {
                allArticles = allArticles.filter { !mutedFeedIDs.contains($0.feedID) }
            }
            let filteredPool = FeedManager.applyAllRules(allArticles, rulesByFeed: rulesByFeed)
            if iteration == 0 {
                latestFallback = Array(filteredPool.prefix(limit))
            }
            let unreadArticles = filteredPool.filter { !$0.isRead }
            if unreadArticles.count >= limit || fetchedCount < fetchLimit {
                return unreadArticles.isEmpty ? latestFallback : Array(unreadArticles.prefix(limit))
            }
            fetchLimit *= 2
        }
        return latestFallback
    }

    private nonisolated static func loadEntityData(database: DatabaseManager) throws -> DiscoverEntityData {
        let sevenDaysAgo = Date().addingTimeInterval(-7 * 24 * 3600)
        let topTopics = try database.topEntities(
            types: ["organization", "place"],
            since: sevenDaysAgo,
            limit: 50
        )
        let topPeople = try database.topEntities(
            type: "person",
            since: sevenDaysAgo,
            limit: 50
        )

        var sectionItems: [DiscoverEntitySection] = []
        for topic in topTopics.prefix(3) {
            try Task.checkCancellation()
            let articles = try database.articlesForEntity(
                name: topic.name,
                types: ["organization", "place"],
                limit: 10
            )
            if !articles.isEmpty {
                sectionItems.append(DiscoverEntitySection(
                    name: topic.name,
                    types: ["organization", "place"],
                    articles: articles
                ))
            }
        }
        return DiscoverEntityData(sections: sectionItems, topics: topTopics, people: topPeople)
    }

    @MainActor
    private func applyLoadedData(
        articles: TodayArticleData,
        recentContent: [Article],
        entityData: DiscoverEntityData,
        dataRevision: Int
    ) {
        withAnimation(.smooth.speed(2.0)) {
            recentArticles = articles.recent
            recentContentArticles = recentContent
            bookmarkedArticles = articles.bookmarks
            unreadPodcastEpisodes = articles.podcastEpisodes
            unreadVideoEpisodes = articles.videoEpisodes
            entitySections = entityData.sections
            allTopics = entityData.topics
            allPeople = entityData.people
            hasLoadedInitially = true
            lastLoadedRevision = dataRevision
        }
    }
}

private struct TodayArticleData {
    let recent: [Article]
    let recentContent: [Article]
    let bookmarks: [Article]
    let podcastEpisodes: [Article]
    let videoEpisodes: [Article]
}
