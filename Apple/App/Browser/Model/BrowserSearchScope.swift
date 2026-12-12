import EnhancedNavigation
import Foundation
import Hanami

enum BrowserSearchScope: Codable, Hashable, Sendable {
    case everything
    case feed(Int64)
    case list(Int64)
    case bookmarkFolder(Int64)
    case feedSection(FeedSection)

    var isScoped: Bool {
        self != .everything
    }

    var pickerLabel: String {
        switch self {
        case .everything:
            String(localized: "SearchScope.Everything", table: "Browser")
        case .feed:
            String(localized: "SearchScope.InThisFeed", table: "Browser")
        case .list:
            String(localized: "SearchScope.InThisList", table: "Browser")
        case .bookmarkFolder:
            String(localized: "SearchScope.InThisFolder", table: "Browser")
        case .feedSection:
            String(localized: "SearchScope.InThisSection", table: "Browser")
        }
    }

    var bookmarkFolderID: Int64? {
        if case .bookmarkFolder(let folderID) = self { return folderID }
        return nil
    }

    var persistenceToken: String? {
        switch self {
        case .everything: nil
        case .feed(let feedID): "feed:\(feedID)"
        case .list(let listID): "list:\(listID)"
        case .bookmarkFolder(let folderID): "bookmarkFolder:\(folderID)"
        case .feedSection(let section): "feedSection:\(section.rawValue)"
        }
    }

    @MainActor
    func resolvedFeedIDs(in feedManager: FeedManager) -> [Int64]? {
        switch self {
        case .everything, .bookmarkFolder:
            return nil
        case .feed(let feedID):
            return [feedID]
        case .list(let listID):
            guard let list = feedManager.lists.first(where: { $0.id == listID }) else { return [] }
            return Array(feedManager.feedIDs(for: list))
        case .feedSection(let section):
            return feedManager.feeds.filter { $0.feedSection == section }.map(\.id)
        }
    }

    @MainActor
    func searchSubtitle(in feedManager: FeedManager) -> String {
        switch self {
        case .everything:
            return String(localized: "Location.SearchSubtitle", table: "Browser")
        case .feed(let feedID):
            return feedManager.feedsByID[feedID]?.title
                ?? String(localized: "SearchScope.InThisFeed", table: "Browser")
        case .list(let listID):
            return feedManager.lists.first(where: { $0.id == listID })?.name
                ?? String(localized: "SearchScope.InThisList", table: "Browser")
        case .bookmarkFolder(let folderID):
            return feedManager.bookmarkFolders.first(where: { $0.id == folderID })?.name
                ?? String(localized: "SearchScope.InThisFolder", table: "Browser")
        case .feedSection(let section):
            return section.localizedTitle
        }
    }

    @MainActor
    static func contextualScope(for tab: BrowserTab) -> BrowserSearchScope? {
        if let pathToken = tab.pageIdentity?.pathToken {
            return from(pathToken: pathToken)
        }
        return from(location: tab.root)
    }

    private static func from(pathToken: BrowserPathToken) -> BrowserSearchScope? {
        switch pathToken {
        case .feed(let feedID):
            return .feed(feedID)
        case .list(let listID):
            return .list(listID)
        case .bookmarkFolder(let folderID):
            return .bookmarkFolder(folderID)
        case .feedSection(let rawValue):
            return FeedSection(rawValue: rawValue).map(BrowserSearchScope.feedSection)
        case .location(let token):
            return BrowserLocation.resolve(token: token).flatMap(from(location:))
        default:
            return nil
        }
    }

    private static func from(location: BrowserLocation) -> BrowserSearchScope? {
        switch location {
        case .feed(let feedID):
            return .feed(feedID)
        case .list(let listID):
            return .list(listID)
        case .feedSection(let section):
            return .feedSection(section)
        case .search(_, let scope):
            return scope.isScoped ? scope : nil
        default:
            return nil
        }
    }

    static func resolve(kind: String, value: String) -> BrowserSearchScope? {
        switch kind {
        case "feed": return Int64(value).map(BrowserSearchScope.feed)
        case "list": return Int64(value).map(BrowserSearchScope.list)
        case "bookmarkFolder": return Int64(value).map(BrowserSearchScope.bookmarkFolder)
        case "feedSection": return FeedSection(rawValue: value).map(BrowserSearchScope.feedSection)
        default: return nil
        }
    }
}

struct OmniboxSearchTaskKey: Hashable, Sendable {
    let query: String
    let scope: BrowserSearchScope
}
