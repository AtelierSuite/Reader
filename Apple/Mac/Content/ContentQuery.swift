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

    private struct QueryKey: Equatable {
        let location: BrowserLocation
        let bookmarkScope: BookmarkSmartGroup
        let revision: Int
    }

    private struct QueryResult {
        let location: BrowserLocation
        let bookmarkScope: BookmarkSmartGroup
        let revision: Int
        let articles: [Article]
    }

    func articles(for location: BrowserLocation) -> [Article] {
        let revision = feedManager.dataRevision
        if let lastResult = Self.lastResult, lastResult.location == location,
           lastResult.bookmarkScope == bookmarkScope, lastResult.revision == revision {
            return lastResult.articles
        }
        let articles = queryArticles(for: location)
        Self.lastResult = QueryResult(
            location: location, bookmarkScope: bookmarkScope, revision: revision, articles: articles
        )
        return articles
    }

    /// Runs the query off the main thread; the synchronous `articles(for:)` then reuses the result.
    func loadArticles(for location: BrowserLocation) async -> [Article] {
        let revision = feedManager.dataRevision
        if let lastResult = Self.lastResult, lastResult.location == location,
           lastResult.bookmarkScope == bookmarkScope, lastResult.revision == revision {
            return lastResult.articles
        }
        let key = QueryKey(location: location, bookmarkScope: bookmarkScope, revision: revision)
        if let inFlightLoad = Self.inFlightLoad, inFlightLoad.key == key {
            return await inFlightLoad.task.value
        }
        let task = Task { await loadQueriedArticles(for: location) }
        Self.inFlightLoad = (key, task)
        let articles = await task.value
        if Self.inFlightLoad?.key == key {
            Self.inFlightLoad = nil
        }
        if feedManager.dataRevision == revision {
            Self.lastResult = QueryResult(
                location: location, bookmarkScope: bookmarkScope, revision: revision, articles: articles
            )
        }
        return articles
    }

    private func loadQueriedArticles(for location: BrowserLocation) async -> [Article] {
        switch location {
        case .startPage, .allContent:
            return await feedManager.loadAllArticles(olderLimit: 500)
        case .feedSection(let section):
            return await feedManager.loadArticles(for: section, limit: 500)
        case .feed(let feedID):
            guard let feed = feedManager.feedsByID[feedID] else { return [] }
            return await feedManager.loadArticles(for: feed, limit: 500)
        case .list(let listID):
            guard let list = feedManager.lists.first(where: { $0.id == listID }) else { return [] }
            return await feedManager.loadArticles(for: list, limit: 500)
        case .bookmarks, .bookmarkFolder, .bookmarkTag, .search, .topic, .person:
            guard let request = DatabaseContentRequest(location: location, bookmarkScope: bookmarkScope) else {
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

    private func queryArticles(for location: BrowserLocation) -> [Article] {
        switch location {
        case .startPage, .allContent:
            feedManager.todayArticles() + feedManager.olderArticles(limit: 500)
        case .feedSection(let section):
            feedManager.articles(for: section, limit: 500)
        case .feed, .list:
            sourceArticles(for: location)
        case .bookmarks, .bookmarkFolder, .bookmarkTag:
            bookmarkArticles(for: location)
        case .search, .topic, .person:
            matchingArticles(for: location)
        case .article, .topics, .analytics, .webPage:
            []
        }
    }

    private func sourceArticles(for location: BrowserLocation) -> [Article] {
        switch location {
        case .feed(let feedID):
            feedManager.feedsByID[feedID].map { feedManager.articles(for: $0, limit: 500) } ?? []
        case .list(let listID):
            feedManager.lists.first { $0.id == listID }.map { feedManager.articles(for: $0, limit: 500) } ?? []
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
        case .search(let query):
            return (try? database.searchArticles(query: query)) ?? []
        case .topic(let name):
            return (try? database.articlesForEntity(name: name, types: TopicKind.topic.entityTypes, limit: 300)) ?? []
        case .person(let name):
            return (try? database.articlesForEntity(name: name, types: TopicKind.person.entityTypes, limit: 300)) ?? []
        default:
            return []
        }
    }
}
