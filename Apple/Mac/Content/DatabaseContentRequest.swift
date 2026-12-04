import Foundation
import Hanami

/// Pages whose content comes straight from SQLite, in a form that can leave the main thread.
nonisolated enum DatabaseContentRequest: Sendable {
    case bookmarks(BookmarkSmartGroup)
    case bookmarkFolder(Int64)
    case bookmarkTag(Int64)
    case search(String)
    case entity(name: String, types: [String])

    @MainActor
    init?(location: BrowserLocation, bookmarkScope: BookmarkSmartGroup) {
        switch location {
        case .bookmarks: self = .bookmarks(bookmarkScope)
        case .bookmarkFolder(let folderID): self = .bookmarkFolder(folderID)
        case .bookmarkTag(let tagID): self = .bookmarkTag(tagID)
        case .search(let query): self = .search(query)
        case .topic(let name): self = .entity(name: name, types: TopicKind.topic.entityTypes)
        case .person(let name): self = .entity(name: name, types: TopicKind.person.entityTypes)
        default: return nil
        }
    }

    func articles(in database: DatabaseManager) -> [Article] {
        switch self {
        case .bookmarks(.all): (try? database.bookmarkedArticles()) ?? []
        case .bookmarks(.unread): (try? database.unreadBookmarkedArticles()) ?? []
        case .bookmarks(.unsorted): (try? database.unorganizedBookmarkedArticles()) ?? []
        case .bookmarkFolder(let folderID): (try? database.bookmarkedArticles(inFolderID: folderID)) ?? []
        case .bookmarkTag(let tagID): (try? database.bookmarkedArticles(taggedWithID: tagID)) ?? []
        case .search(let query): (try? database.searchArticles(query: query)) ?? []
        case .entity(let name, let types): (try? database.articlesForEntity(name: name, types: types, limit: 300)) ?? []
        }
    }
}
