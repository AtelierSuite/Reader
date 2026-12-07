import Foundation
import Hanami

/// Bookmark folders, tags, details and the Bookmarks pages' search, scope and sort, as the Mac offers them.
@MainActor
enum Bookmarks {

    static func sidebar(_ manager: FeedManager) -> [String: Any] {
        let folderCounts = manager.bookmarkCountsByFolderID()
        let folders = manager.bookmarkFolders
            .filter { $0.parentFolderID == nil }
            .sorted { $0.sortOrder < $1.sortOrder }
            .map { folder -> [String: Any] in
                ["id": folder.id, "name": folder.name, "icon": folder.icon, "count": folderCounts[folder.id] ?? 0]
            }
        let tags = manager.bookmarkTagsInUse()
            .sorted { $0.tag.name.localizedStandardCompare($1.tag.name) == .orderedAscending }
            .map { entry -> [String: Any] in ["id": entry.tag.id, "name": entry.tag.name, "count": entry.count] }
        return ["folders": folders, "tags": tags]
    }

    static func browse(
        _ articles: [Article], location: Location, json: [String: Any], in manager: FeedManager
    ) async -> [Article] {
        guard location.isBookmarksPage else { return articles }
        var articles = articles
        if case .bookmarks = location, let scope = (json["bookmarkScope"] as? String).flatMap(BookmarkSmartGroup.init(rawValue:)) {
            let database = manager.database
            switch scope {
            case .all: break
            case .unread: articles = await Task.detached { (try? database.unreadBookmarkedArticles()) ?? [] }.value
            case .unsorted: articles = manager.unorganizedBookmarkedArticles()
            }
        }
        let query = (json["bookmarkQuery"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        if !query.isEmpty {
            let database = manager.database
            let tagNames = await Task.detached { (try? database.bookmarkTagNamesByArticleID()) ?? [:] }.value
            articles = articles.filter { matches($0, query: query, tagNames: tagNames[$0.id] ?? []) }
        }
        return sorted(articles, by: sortOrder) { article in
            manager.feedsByID[article.feedID]?.title ?? URL(string: article.url)?.host() ?? article.url
        }
    }

    static var sortOrder: BookmarkSortOrder {
        UserDefaults.standard.string(forKey: BookmarkSortOrder.storageKey).flatMap(BookmarkSortOrder.init(rawValue:)) ?? .newest
    }

    static func perform(_ command: String, _ json: [String: Any], in manager: FeedManager) throws -> (handled: Bool, result: Any?, output: Data?) {
        switch command {
        case "saveBookmarkFolder":
            let name = (json["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { throw BridgeError.missing("name") }
            let icon = json["icon"] as? String ?? "book.closed"
            if let id = Bridge.int64(json["id"]), let folder = manager.bookmarkFolders.first(where: { $0.id == id }) {
                manager.updateBookmarkFolder(folder, name: name, icon: icon)
                return (true, id, nil)
            }
            return (true, try manager.createBookmarkFolder(name: name, icon: icon), nil)
        case "deleteBookmarkFolder":
            manager.deleteBookmarkFolder(try folder(json, in: manager), removeBookmarks: json["removeBookmarks"] as? Bool ?? false)
            return (true, nil, nil)
        case "moveBookmark":
            guard let articleID = Bridge.int64(json["articleID"]) else { throw BridgeError.missing("articleID") }
            manager.moveBookmark(articleID: articleID, to: try folder(json, in: manager))
            return (true, nil, nil)
        case "renameBookmarkTag":
            let name = (json["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { throw BridgeError.missing("name") }
            manager.renameBookmarkTag(try tag(json, in: manager), to: name)
            return (true, nil, nil)
        case "deleteBookmarkTag":
            manager.deleteBookmarkTag(try tag(json, in: manager))
            return (true, nil, nil)
        case "bookmarkDetails":
            guard let id = Bridge.int64(json["id"]), let article = manager.article(byID: id) else { throw BridgeError.notFound }
            return (true, [
                "title": article.displayTitle,
                "originalTitle": article.title,
                "tags": manager.bookmarkTags(forArticleID: id).map { ["id": $0.id, "name": $0.name] },
                "allTags": manager.allBookmarkTags().map(\.name),
                "folderID": manager.bookmarkFolderID(forArticleID: id) ?? NSNull(),
            ] as [String: Any], nil)
        case "saveBookmarkDetails":
            guard let id = Bridge.int64(json["id"]), let article = manager.article(byID: id) else { throw BridgeError.notFound }
            let title = (json["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            manager.setBookmarkCustomTitle(title.isEmpty || title == article.title ? nil : title, forArticleID: id)
            if let names = json["tags"] as? [String] {
                let wanted = Set(names.map(BookmarkTag.normalized).filter { !$0.isEmpty })
                let current = manager.bookmarkTags(forArticleID: id)
                for tag in current where !wanted.contains(BookmarkTag.normalized(tag.name)) {
                    manager.removeBookmarkTag(tag, fromArticleID: id)
                }
                let kept = Set(current.map { BookmarkTag.normalized($0.name) })
                for name in names where !kept.contains(BookmarkTag.normalized(name)) && !BookmarkTag.normalized(name).isEmpty {
                    manager.addBookmarkTag(named: name.trimmingCharacters(in: .whitespaces), toArticleID: id)
                }
            }
            return (true, nil, nil)
        case "setBookmarkSort":
            guard let order = (json["order"] as? String).flatMap(BookmarkSortOrder.init(rawValue:)) else { throw BridgeError.missing("order") }
            UserDefaults.standard.set(order.rawValue, forKey: BookmarkSortOrder.storageKey)
            return (true, nil, nil)
        case "removeReadBookmarks":
            try manager.database.removeReadBookmarks()
            manager.bumpDataRevision()
            return (true, nil, nil)
        case "exportBookmarks":
            guard let format = (json["format"] as? String).flatMap(BookmarkExportFormat.init(rawValue:)) else { throw BridgeError.missing("format") }
            let items = try manager.database.exportableBookmarks()
            let unsorted = String(localized: "Bookmarks.Unsorted", table: "Articles")
            return (true, nil, Data(BookmarkExporter.export(items, as: format, unsortedFolderName: unsorted).utf8))
        default:
            return (false, nil, nil)
        }
    }

    private static func folder(_ json: [String: Any], in manager: FeedManager) throws -> BookmarkFolder {
        guard let id = Bridge.int64(json["folderID"] ?? json["id"]),
              let folder = manager.bookmarkFolders.first(where: { $0.id == id }) else { throw BridgeError.missing("folderID") }
        return folder
    }

    private static func tag(_ json: [String: Any], in manager: FeedManager) throws -> BookmarkTag {
        guard let id = Bridge.int64(json["id"]), let tag = manager.allBookmarkTags().first(where: { $0.id == id }) else {
            throw BridgeError.missing("id")
        }
        return tag
    }

    private static func matches(_ article: Article, query: String, tagNames: [String]) -> Bool {
        if article.displayTitle.localizedCaseInsensitiveContains(query) { return true }
        if article.title.localizedCaseInsensitiveContains(query) { return true }
        if article.url.localizedCaseInsensitiveContains(query) { return true }
        if let summary = article.summary, summary.localizedCaseInsensitiveContains(query) { return true }
        return tagNames.contains { $0.localizedCaseInsensitiveContains(query) }
    }

    private static func sorted(_ articles: [Article], by order: BookmarkSortOrder, siteName: (Article) -> String) -> [Article] {
        switch order {
        case .newest: articles
        case .oldest: articles.reversed()
        case .title: articles.sorted { $0.displayTitle.localizedStandardCompare($1.displayTitle) == .orderedAscending }
        case .site:
            articles.sorted { first, second in
                let firstSite = siteName(first)
                let secondSite = siteName(second)
                guard firstSite != secondSite else { return false }
                return firstSite.localizedStandardCompare(secondSite) == .orderedAscending
            }
        }
    }
}
