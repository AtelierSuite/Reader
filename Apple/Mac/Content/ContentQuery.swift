import Foundation
import Hanami

struct ContentQuery {

    let feedManager: FeedManager
    /// Which bookmarks the Bookmarks page lists.
    var bookmarkScope: BookmarkSmartGroup = .all

    /// Showing a page asks for its content from the detail pane, the list and
    /// the toolbar's style item in turn, so the last result is kept until the data changes.
    private static var lastResult: QueryResult?
    private static var inFlightLoad: (key: QueryKey, task: Task<[Article], Never>)?

    /// Feeds, sections, lists and All Content load this many at a time; scrolling
    /// past the end of what has loaded raises the page's limit by another page.
    static let pageSize = 500
    private static var limits: [BrowserLocation: Int] = [:]

    static func limit(for location: BrowserLocation) -> Int {
        limits[location] ?? pageSize
    }

    static func resetLimit(for location: BrowserLocation) {
        limits[location] = nil
    }

    /// Raises the limit when the last load filled it, so there may be more.
    static func raiseLimitIfFilled(for location: BrowserLocation, loadedCount: Int) -> Bool {
        guard location.isLimitedByContentQuery, loadedCount >= limit(for: location) else { return false }
        limits[location] = limit(for: location) + pageSize
        return true
    }

    private struct QueryKey: Equatable {
        let location: BrowserLocation
        let bookmarkScope: BookmarkSmartGroup
        let revision: Int
        let limit: Int
    }

    private struct QueryResult {
        let key: QueryKey
        let articles: [Article]
    }

    private func key(for location: BrowserLocation) -> QueryKey {
        QueryKey(
            location: location,
            bookmarkScope: bookmarkScope,
            revision: feedManager.dataRevision,
            limit: Self.limit(for: location)
        )
    }

    func articles(for location: BrowserLocation) -> [Article] {
        let key = key(for: location)
        if let lastResult = Self.lastResult, lastResult.key == key {
            return lastResult.articles
        }
        let articles = queryArticles(for: location, limit: key.limit)
        Self.lastResult = QueryResult(key: key, articles: articles)
        return articles
    }

    /// Runs the query off the main thread; the synchronous `articles(for:)` then reuses the result.
    func loadArticles(for location: BrowserLocation) async -> [Article] {
        let key = key(for: location)
        if let lastResult = Self.lastResult, lastResult.key == key {
            return lastResult.articles
        }
        if let inFlightLoad = Self.inFlightLoad, inFlightLoad.key == key {
            return await inFlightLoad.task.value
        }
        let task = Task { await loadQueriedArticles(for: location, limit: key.limit) }
        Self.inFlightLoad = (key, task)
        let articles = await task.value
        if Self.inFlightLoad?.key == key {
            Self.inFlightLoad = nil
        }
        if feedManager.dataRevision == key.revision {
            Self.lastResult = QueryResult(key: key, articles: articles)
        }
        return articles
    }

    private func loadQueriedArticles(for location: BrowserLocation, limit: Int) async -> [Article] {
        switch location {
        case .startPage, .allContent:
            return await feedManager.loadAllArticles(olderLimit: limit)
        case .feedSection(let section):
            return await feedManager.loadArticles(for: section, limit: limit)
        case .feed(let feedID):
            guard let feed = feedManager.feedsByID[feedID] else { return [] }
            return await feedManager.loadArticles(for: feed, limit: limit)
        case .list(let listID):
            guard let list = feedManager.lists.first(where: { $0.id == listID }) else { return [] }
            return await feedManager.loadArticles(for: list, limit: limit)
        case .bookmarks, .bookmarkFolder, .bookmarkTag, .search, .topic, .person:
            guard let request = DatabaseContentRequest(
                location: location,
                bookmarkScope: bookmarkScope,
                feedManager: feedManager
            ) else {
                return []
            }
            let database = feedManager.database
            return await Task.detached(priority: .userInitiated) {
                request.articles(in: database)
            }.value
        case .article, .topics, .analytics, .webPage:
            return []
        }
    }

    private func queryArticles(for location: BrowserLocation, limit: Int) -> [Article] {
        switch location {
        case .startPage, .allContent:
            feedManager.todayArticles() + feedManager.olderArticles(limit: limit)
        case .feedSection(let section):
            feedManager.articles(for: section, limit: limit)
        case .feed, .list:
            sourceArticles(for: location, limit: limit)
        case .bookmarks, .bookmarkFolder, .bookmarkTag:
            bookmarkArticles(for: location)
        case .search, .topic, .person:
            matchingArticles(for: location)
        case .article, .topics, .analytics, .webPage:
            []
        }
    }

    private func sourceArticles(for location: BrowserLocation, limit: Int) -> [Article] {
        switch location {
        case .feed(let feedID):
            feedManager.feedsByID[feedID].map { feedManager.articles(for: $0, limit: limit) } ?? []
        case .list(let listID):
            feedManager.lists.first { $0.id == listID }.map { feedManager.articles(for: $0, limit: limit) } ?? []
        default:
            []
        }
    }

    private func bookmarkArticles(for location: BrowserLocation) -> [Article] {
        switch location {
        case .bookmarkFolder(let folderID):
            feedManager.bookmarkFolders.first { $0.id == folderID }.map(feedManager.bookmarkedArticles(in:)) ?? []
        case .bookmarkTag(let tagID):
            feedManager.allBookmarkTags()
                .first { $0.id == tagID }
                .map(feedManager.bookmarkedArticles(taggedWith:)) ?? []
        default:
            switch bookmarkScope {
            case .all: (try? feedManager.database.bookmarkedArticles()) ?? []
            case .unread: (try? feedManager.database.unreadBookmarkedArticles()) ?? []
            case .unsorted: (try? feedManager.database.unorganizedBookmarkedArticles()) ?? []
            }
        }
    }

    private func matchingArticles(for location: BrowserLocation) -> [Article] {
        let database = feedManager.database
        switch location {
        case .search(let query, let scope):
            return (try? database.searchArticles(
                query: query,
                feedIDs: scope.resolvedFeedIDs(in: feedManager),
                bookmarkFolderID: scope.bookmarkFolderID
            )) ?? []
        case .topic(let name):
            return (try? database.articlesForEntity(name: name, types: TopicKind.topic.entityTypes, limit: 300)) ?? []
        case .person(let name):
            return (try? database.articlesForEntity(name: name, types: TopicKind.person.entityTypes, limit: 300)) ?? []
        default:
            return []
        }
    }
}

private extension BrowserLocation {
    var isLimitedByContentQuery: Bool {
        switch self {
        case .startPage, .allContent, .feedSection, .feed, .list: true
        default: false
        }
    }
}
