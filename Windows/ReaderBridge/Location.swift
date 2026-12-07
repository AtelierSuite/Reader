import Foundation
import Hanami

/// A page of content, named as the host names it: `allContent`, `bookmarks`, `section:<name>`,
/// `feed:<id>`, `list:<id>` or `search:<query>`.
@MainActor
enum Location {
    case allContent
    case bookmarks
    case section(FeedSection)
    case feed(Int64)
    case list(Int64)
    case search(String)
    case bookmarkFolder(Int64)
    case bookmarkTag(Int64)

    init(_ value: Any?) throws {
        guard let text = value as? String else { throw BridgeError.missing("location") }
        let parts = text.split(separator: ":", maxSplits: 1).map(String.init)
        switch (parts.first, parts.count > 1 ? parts[1] : nil) {
        case ("allContent", nil): self = .allContent
        case ("bookmarks", nil): self = .bookmarks
        case ("section", let name?):
            guard let section = FeedSection(rawValue: name) else { throw BridgeError.badLocation(text) }
            self = .section(section)
        case ("feed", let id?):
            guard let id = Int64(id) else { throw BridgeError.badLocation(text) }
            self = .feed(id)
        case ("list", let id?):
            guard let id = Int64(id) else { throw BridgeError.badLocation(text) }
            self = .list(id)
        case ("search", let query?):
            self = .search(query)
        case ("bookmarkFolder", let id?):
            guard let id = Int64(id) else { throw BridgeError.badLocation(text) }
            self = .bookmarkFolder(id)
        case ("bookmarkTag", let id?):
            guard let id = Int64(id) else { throw BridgeError.badLocation(text) }
            self = .bookmarkTag(id)
        default:
            throw BridgeError.badLocation(text)
        }
    }

    var scope: String {
        switch self {
        case .allContent, .bookmarks, .search, .bookmarkFolder, .bookmarkTag: "all"
        case .section(let section): "section.\(section.rawValue)"
        case .feed(let id): "feed.\(id)"
        case .list(let id): "list.\(id)"
        }
    }

    func feeds(in manager: FeedManager) -> [Feed] {
        switch self {
        case .allContent, .bookmarks, .search, .bookmarkFolder, .bookmarkTag: manager.feeds
        case .section(let section): manager.feeds.filter { $0.feedSection == section }
        case .feed(let id): manager.feedsByID[id].map { [$0] } ?? []
        case .list(let id): manager.feeds.filter { manager.listFeedIDs[id]?.contains($0.id) ?? false }
        }
    }

    func articles(in manager: FeedManager) async -> [Article] {
        switch self {
        case .allContent:
            return await manager.loadAllArticles(olderLimit: 500)
        case .bookmarks:
            let database = manager.database
            return await Task.detached { (try? database.bookmarkedArticles()) ?? [] }.value
        case .section(let section):
            return await manager.loadArticles(for: section, limit: 500)
        case .feed(let id):
            guard let feed = manager.feedsByID[id] else { return [] }
            return await manager.loadArticles(for: feed, limit: 500)
        case .list(let id):
            guard let list = manager.lists.first(where: { $0.id == id }) else { return [] }
            return await manager.loadArticles(for: list, limit: 500)
        case .search(let query):
            let database = manager.database
            return await Task.detached { (try? database.searchArticles(query: query)) ?? [] }.value
        case .bookmarkFolder(let id):
            return manager.bookmarkFolders.first { $0.id == id }.map(manager.bookmarkedArticles(in:)) ?? []
        case .bookmarkTag(let id):
            return manager.allBookmarkTags().first { $0.id == id }.map(manager.bookmarkedArticles(taggedWith:)) ?? []
        }
    }

    func markAllRead(in manager: FeedManager) {
        switch self {
        case .allContent: manager.markAllRead()
        case .bookmarks, .search, .bookmarkFolder, .bookmarkTag: break
        case .section(let section): manager.markAllRead(for: section)
        case .feed(let id): manager.feedsByID[id].map(manager.markAllRead(feed:))
        case .list(let id): manager.lists.first { $0.id == id }.map(manager.markAllRead(for:))
        }
    }

    var isBookmarksPage: Bool {
        switch self {
        case .bookmarks, .bookmarkFolder, .bookmarkTag: true
        default: false
        }
    }

    var canMarkAllRead: Bool {
        switch self {
        case .bookmarks, .search, .bookmarkFolder, .bookmarkTag: false
        default: true
        }
    }

    func refresh(in manager: FeedManager) async {
        switch self {
        case .allContent, .bookmarks, .search, .bookmarkFolder, .bookmarkTag:
            await manager.refreshAllFeeds()
        default:
            await manager.refreshFeeds(scope: scope, feeds: feeds(in: manager))
        }
    }

    /// The page's own Hide Read Content choice, keyed as on iOS and the Mac.
    func pageKey(in manager: FeedManager) -> String? {
        switch self {
        case .allContent: ContentPageKey.section(nil)
        case .section(let section): ContentPageKey.section(section)
        case .feed(let id): manager.feedsByID[id].map(manager.pageKey(for:))
        case .list(let id): manager.lists.first { $0.id == id }.map(manager.pageKey(for:))
        case .bookmarks, .search, .bookmarkFolder, .bookmarkTag: nil
        }
    }

    /// The display style's key, as on iOS and the Mac.
    var styleKey: String {
        switch self {
        case .allContent: "all"
        case .section(let section): "home.\(section.rawValue)"
        case .feed(let id): String(id)
        case .list(let id): "list.\(id)"
        case .bookmarks: "bookmarks"
        case .search: "search"
        case .bookmarkFolder(let id): "bookmarks.folder.\(id)"
        case .bookmarkTag(let id): "bookmarks.tag.\(id)"
        }
    }
}
