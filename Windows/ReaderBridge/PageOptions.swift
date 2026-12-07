import Foundation
import Hanami

/// A page's Hide Read Content choice and display style, decided as the Mac's
/// `ContentStyleContext` decides them.
@MainActor
struct PageOptions {

    let location: Location
    let manager: FeedManager
    let hasImages: Bool
    let hasAudio: Bool

    private var feed: Feed? {
        if case .feed(let id) = location { manager.feedsByID[id] } else { nil }
    }

    private var section: FeedSection? {
        if case .section(let section) = location { section } else { nil }
    }

    var hidesRead: Bool? {
        location.pageKey(in: manager).map(manager.hidesReadContent(onPage:))
    }

    var storedStyle: FeedDisplayStyle {
        if let raw = UserDefaults.standard.string(forKey: "Display.Style.\(location.styleKey)"),
           let style = FeedDisplayStyle(rawValue: raw) {
            return style
        }
        if feed?.isPodcast ?? (section == .podcasts) { return .podcast }
        if feed?.isVideoFeed ?? [.youtube, .vimeo, .niconico].contains(section) { return .video }
        if let preferred = feed?.preferredDisplayStyle { return preferred }
        if feed?.isTimelineViewDomain ?? false { return .timeline }
        if feed?.isFeedCompactViewDomain ?? false { return .feedCompact }
        if feed?.isFeedViewDomain ?? [.x, .fediverse, .bluesky].contains(section) { return .feed }
        let defaultRaw = UserDefaults.standard.string(forKey: "Display.DefaultStyle") ?? ""
        return FeedDisplayStyle(rawValue: defaultRaw) ?? .inbox
    }

    var effectiveStyle: FeedDisplayStyle {
        isAvailable(storedStyle) ? storedStyle : .inbox
    }

    func isAvailable(_ style: FeedDisplayStyle) -> Bool {
        if style.requiresImages && !hasImages { return false }
        if style == .podcast && !(feed?.isPodcast ?? (section == .podcasts) || hasAudio) { return false }
        if style == .timeline && location.styleKey == "all" { return false }
        return true
    }

    var json: [String: Any] {
        [
            "hidesRead": hidesRead.map { $0 as Any } ?? NSNull(),
            "canMarkAllRead": location.canMarkAllRead,
            "bookmarkSort": Bookmarks.sortOrder.rawValue,
            "style": effectiveStyle.rawValue,
            "styles": FeedDisplayStyleSection.allCases.compactMap { section -> [String: Any]? in
                let styles = section.styles.filter(isAvailable)
                guard !styles.isEmpty else { return nil }
                return [
                    "title": section.localizedTitle,
                    "styles": styles.map { ["id": $0.rawValue, "name": $0.localizedName] },
                ]
            },
        ]
    }
}
