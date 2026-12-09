import SwiftUI
import Hanami

/// A page whose display style can be set from Settings.
struct DisplayStylePage: Identifiable, Hashable {

    enum Kind: Hashable {
        case fallback
        case search
        case allContent
        case bookmarks
        case section(FeedSection)
        case list(id: Int64)
        case feed(id: Int64)
    }

    let kind: Kind
    let title: String

    var id: Kind { kind }

    var storageKey: String {
        switch kind {
        case .fallback: "Display.DefaultStyle"
        case .search: "Search.DisplayStyle"
        case .bookmarks: "Display.DefaultBookmarksStyle"
        default: "Display.Style.\(pageKey ?? "")"
        }
    }

    /// The key the page itself saves its style under, for pages that have one.
    var pageKey: String? {
        switch kind {
        case .allContent: "all"
        case .section(let section): "home.\(section.rawValue)"
        case .list(let listID): "list.\(listID)"
        case .feed(let feedID): String(feedID)
        case .fallback, .search, .bookmarks: nil
        }
    }

    var symbol: String {
        switch kind {
        case .fallback: "square.grid.2x2"
        case .search: "magnifyingglass"
        case .allContent: "tray.full"
        case .bookmarks: "bookmark"
        case .section: "square.stack"
        case .list: "list.bullet"
        case .feed: "dot.radiowaves.up.forward"
        }
    }
}
