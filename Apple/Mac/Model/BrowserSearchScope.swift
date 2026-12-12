import Foundation
import Hanami

enum BrowserSearchScope: Hashable, Sendable {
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

    static func contextualScope(for location: BrowserLocation) -> BrowserSearchScope? {
        switch location {
        case .feed(let feedID):
            return .feed(feedID)
        case .list(let listID):
            return .list(listID)
        case .bookmarkFolder(let folderID):
            return .bookmarkFolder(folderID)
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
