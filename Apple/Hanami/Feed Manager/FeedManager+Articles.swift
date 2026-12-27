import Foundation

public extension FeedManager {

    // MARK: - Chunk Boundaries

    static var chunkWalkLimit: Int { 365 * 2 }

    /// Returns the 00:00-local chunk boundary at or before `date`.
    static func chunkStart(for date: Date) -> Date {
        Calendar.current.startOfDay(for: date)
    }

    static func chunkEnd(for chunkStart: Date) -> Date {
        Calendar.current.date(byAdding: .hour, value: 24, to: chunkStart) ?? chunkStart
    }

    // MARK: - Article Queries

    func todayArticles() -> [Article] {
        _ = dataRevision
        let startOfToday = Calendar.current.startOfDay(for: Date())
        var all = (try? database.allArticlesList(since: startOfToday)) ?? []
        let muted = mutedFeedIDs
        if !muted.isEmpty {
            all = all.filter { !muted.contains($0.feedID) }
        }
        return applyAllRules(all)
    }

    func overnightArticles() -> [Article] {
        _ = dataRevision
        let now = Date()
        let midnight = Calendar.current.startOfDay(for: now)
        let allOvernight = (try? database.allArticles(from: midnight, to: now)) ?? []
        return filterExcludingPodcastsAndVideos(allOvernight)
    }

    func todaySummaryArticles() -> [Article] {
        _ = dataRevision
        let midnight = Calendar.current.startOfDay(for: Date())
        let allToday = (try? database.allArticles(from: midnight, to: Date())) ?? []
        return filterExcludingPodcastsAndVideos(allToday)
    }

    func afternoonBriefArticles() -> [Article] {
        _ = dataRevision
        let now = Date()
        let midnight = Calendar.current.startOfDay(for: now)
        let articles = (try? database.allArticles(from: midnight, to: now)) ?? []
        return filterExcludingPodcastsAndVideos(articles)
    }

    func olderArticles(limit: Int = 200) -> [Article] {
        _ = dataRevision
        let startOfToday = Calendar.current.startOfDay(for: Date())
        let muted = mutedFeedIDs
        return Self.visibleArticles(limit: limit) { count in
            (try? database.allArticlesList(before: startOfToday, limit: count)) ?? []
        } filter: { raw in
            applyAllRules(raw.filter { !muted.contains($0.feedID) })
        }
    }

    func articles(for feed: Feed, limit: Int? = nil, requireUnread: Bool = false) -> [Article] {
        _ = dataRevision
        guard let limit else {
            let all = (try? database.articlesList(forFeedID: feed.id, limit: nil)) ?? []
            return applyRules(all, feedID: feed.id)
        }
        if !requireUnread {
            return Self.visibleArticles(limit: limit) { count in
                (try? database.articlesList(forFeedID: feed.id, limit: count)) ?? []
            } filter: { raw in
                applyRules(raw, feedID: feed.id)
            }
        }
        // Rules hide some of what the query returns, so it widens until enough is left.
        var fetchLimit = max(limit * 2, 50)
        let maxIterations = 20
        for _ in 0..<maxIterations {
            let unread = (try? database.unreadArticlesList(forFeedID: feed.id, limit: fetchLimit)) ?? []
            let shown = applyRules(unread, feedID: feed.id)
            if shown.count >= limit || unread.count < fetchLimit {
                return Array(shown.prefix(limit))
            }
            fetchLimit *= 2
        }
        let unread = (try? database.unreadArticlesList(forFeedID: feed.id, limit: fetchLimit)) ?? []
        return Array(applyRules(unread, feedID: feed.id).prefix(limit))
    }

    func articles(for feed: Feed, since date: Date) -> [Article] {
        _ = dataRevision
        let all = (try? database.articlesList(forFeedID: feed.id, since: date)) ?? []
        return applyRules(all, feedID: feed.id)
    }

    func undatedArticles(for feed: Feed) -> [Article] {
        _ = dataRevision
        let all = (try? database.undatedArticlesList(forFeedID: feed.id)) ?? []
        return applyRules(all, feedID: feed.id)
    }

    func nextArticleChunk(for feed: Feed, before date: Date) -> Date? {
        _ = dataRevision
        var cursor = date
        var iterations = 0
        while iterations < FeedManager.chunkWalkLimit {
            iterations += 1
            guard let earlier = (try? database.earliestArticleDate(forFeedID: feed.id, before: cursor)) ?? nil else {
                return nil
            }
            let chunkStart = FeedManager.chunkStart(for: earlier)
            guard chunkStart < cursor else { return nil }
            let chunkEnd = FeedManager.chunkEnd(for: chunkStart)
            let inChunk = (try? database.articlesList(
                forFeedID: feed.id, from: chunkStart, to: chunkEnd, limit: 10000
            )) ?? []
            if !applyRules(inChunk, feedID: feed.id).isEmpty {
                return chunkStart
            }
            cursor = chunkStart
        }
        return nil
    }

    func articleCount(for feed: Feed) -> Int {
        _ = dataRevision
        return (try? database.articleCount(forFeedID: feed.id)) ?? 0
    }

    func latestPublishedDate(forFeedIDs feedIDs: Set<Int64>) -> Date? {
        _ = dataRevision
        return try? database.latestPublishedDate(forFeedIDs: feedIDs)
    }

    func latestPublishedDate() -> Date? {
        _ = dataRevision
        return try? database.latestPublishedDate()
    }

    func articles(since date: Date) -> [Article] {
        _ = dataRevision
        var all = (try? database.allArticlesList(since: date, limit: nil)) ?? []
        let muted = mutedFeedIDs
        if !muted.isEmpty {
            all = all.filter { !muted.contains($0.feedID) }
        }
        return applyAllRules(all)
    }

    func nextArticleChunk(before date: Date) -> Date? {
        _ = dataRevision
        let muted = mutedFeedIDs
        var cursor = date
        var iterations = 0
        // Cursor must strictly decrease each iteration; cap guards against calendar edge cases.
        while iterations < FeedManager.chunkWalkLimit {
            iterations += 1
            guard let earlier = (try? database.earliestArticleDate(before: cursor)) ?? nil else {
                return nil
            }
            let chunkStart = FeedManager.chunkStart(for: earlier)
            guard chunkStart < cursor else { return nil }
            let chunkEnd = FeedManager.chunkEnd(for: chunkStart)
            let chunkArticles = (try? database.allArticlesList(from: chunkStart, to: chunkEnd, limit: 10000)) ?? []
            var visible = muted.isEmpty ? chunkArticles : chunkArticles.filter { !muted.contains($0.feedID) }
            visible = applyAllRules(visible)
            if !visible.isEmpty {
                return chunkStart
            }
            cursor = chunkStart
        }
        return nil
    }

    func markAllRead(feed: Feed) {
        waitForArticleStateWrites()
        stagedReadChanges.removeAll()
        try? database.markAllRead(feedID: feed.id)
        markAllReadRevisions[pageKey(for: feed), default: 0] &+= 1
        Task { await loadFromDatabaseInBackground(animated: true) }
        updateBadgeCount()
    }

    func markAllRead() {
        waitForArticleStateWrites()
        stagedReadChanges.removeAll()
        try? database.markAllRead()
        markAllReadRevisions[ContentPageKey.section(nil), default: 0] &+= 1
        Task { await loadFromDatabaseInBackground(animated: true) }
        updateBadgeCount()
    }

    func markAllUnread() {
        waitForArticleStateWrites()
        stagedReadChanges.removeAll()
        try? database.markAllUnread()
        Task { await loadFromDatabaseInBackground(animated: true) }
        updateBadgeCount()
    }

    func unreadCount(for feed: Feed) -> Int {
        _ = dataRevision
        return effectiveUnreadCount(forFeedID: feed.id)
    }

    func totalUnreadCount() -> Int {
        _ = dataRevision
        let muted = mutedFeedIDs
        return unreadCounts.keys.reduce(0) { partial, feedID in
            guard !muted.contains(feedID) else { return partial }
            return partial + effectiveUnreadCount(forFeedID: feedID)
        }
    }

    // MARK: - Recently Accessed

    func recentlyAccessedArticles() -> [Article] {
        (try? database.recentlyAccessedArticles()) ?? []
    }

    func clearAccessHistory() {
        try? database.clearAccessHistory()
        Task { await loadFromDatabaseInBackground() }
    }

    // MARK: - Section Queries

    func todayArticles(for section: FeedSection) -> [Article] {
        let sectionFeedIDs = Set(feeds.filter { $0.feedSection == section }.map(\.id))
        return todayArticles().filter { sectionFeedIDs.contains($0.feedID) }
    }

    func olderArticles(for section: FeedSection, limit: Int = 200) -> [Article] {
        let sectionFeedIDs = Set(feeds.filter { $0.feedSection == section }.map(\.id))
        return olderArticles(limit: limit).filter { sectionFeedIDs.contains($0.feedID) }
    }

    func articles(for section: FeedSection, since date: Date) -> [Article] {
        _ = dataRevision
        let muted = mutedFeedIDs
        let sectionFeedIDs = Set(
            feeds
                .filter { $0.feedSection == section && !muted.contains($0.id) }
                .map(\.id)
        )
        guard !sectionFeedIDs.isEmpty else { return [] }
        let pool = (try? database.articlesList(forFeedIDs: sectionFeedIDs, since: date)) ?? []
        return applyAllRules(pool)
    }

    func undatedArticles(for section: FeedSection) -> [Article] {
        _ = dataRevision
        let muted = mutedFeedIDs
        let sectionFeedIDs = Set(
            feeds
                .filter { $0.feedSection == section && !muted.contains($0.id) }
                .map(\.id)
        )
        guard !sectionFeedIDs.isEmpty else { return [] }
        let pool = (try? database.undatedArticlesList(forFeedIDs: sectionFeedIDs)) ?? []
        return applyAllRules(pool)
    }

    func nextArticleChunk(for section: FeedSection, before date: Date) -> Date? {
        _ = dataRevision
        let muted = mutedFeedIDs
        let sectionFeedIDs = Set(
            feeds
                .filter { $0.feedSection == section && !muted.contains($0.id) }
                .map(\.id)
        )
        guard !sectionFeedIDs.isEmpty else { return nil }
        var cursor = date
        var iterations = 0
        while iterations < FeedManager.chunkWalkLimit {
            iterations += 1
            guard let earlier = (try? database.earliestArticleDate(before: cursor)) ?? nil else {
                return nil
            }
            let chunkStart = FeedManager.chunkStart(for: earlier)
            guard chunkStart < cursor else { return nil }
            let chunkEnd = FeedManager.chunkEnd(for: chunkStart)
            let chunkArticles = (try? database.articlesList(
                forFeedIDs: sectionFeedIDs, from: chunkStart, to: chunkEnd, limit: 10000
            )) ?? []
            if !applyAllRules(chunkArticles).isEmpty {
                return chunkStart
            }
            cursor = chunkStart
        }
        return nil
    }

    func markAllRead(forTopic topic: String) {
        waitForArticleStateWrites()
        stagedReadChanges.removeAll()
        let ids = preloadedArticleEntries(forTopic: topic, requireUnread: true).map(\.id)
        try? database.markArticlesRead(ids: ids, read: true)
        markAllReadRevisions[ContentPageKey.topic(topic), default: 0] &+= 1
        Task { await loadFromDatabaseInBackground(animated: true) }
        updateBadgeCount()
    }

    func markAllRead(for section: FeedSection) {
        waitForArticleStateWrites()
        stagedReadChanges.removeAll()
        let sectionFeeds = feeds.filter { $0.feedSection == section }
        for feed in sectionFeeds {
            try? database.markAllRead(feedID: feed.id)
        }
        markAllReadRevisions[ContentPageKey.section(section), default: 0] &+= 1
        Task { await loadFromDatabaseInBackground(animated: true) }
        updateBadgeCount()
    }

    func unreadCount(for section: FeedSection) -> Int {
        _ = dataRevision
        let sectionFeedIDs = Set(feeds.filter { $0.feedSection == section && !$0.isMuted }.map(\.id))
        return sectionFeedIDs.reduce(0) { partial, feedID in
            partial + effectiveUnreadCount(forFeedID: feedID)
        }
    }

    // MARK: - Filtering Helpers

    private func filterExcludingPodcastsAndVideos(_ articles: [Article]) -> [Article] {
        let excludedFeedIDs = Set(feeds.filter { feed in
            feed.isMuted || feed.isPodcast || DisplayStyleSetDomains.style(for: feed.domain) == .video
        }.map(\.id))
        return articles.filter { !excludedFeedIDs.contains($0.feedID) }
    }
}
