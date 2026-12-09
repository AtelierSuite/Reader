import SwiftUI
import Hanami

extension DisplayStylePage {

    var isCustomized: Bool {
        UserDefaults.standard.string(forKey: storageKey) != nil
    }

    /// Only pages that fall back to something else have a choice worth clearing.
    var canReset: Bool {
        kind != .fallback && kind != .search
    }

    @MainActor
    func style(in feedManager: FeedManager) -> FeedDisplayStyle {
        let defaults = UserDefaults.standard
        let fallback = defaults.string(forKey: "Display.DefaultStyle").flatMap(FeedDisplayStyle.init(rawValue:))
            ?? .inbox
        switch kind {
        case .fallback:
            return fallback
        case .search:
            return defaults.string(forKey: storageKey).flatMap(FeedDisplayStyle.init(rawValue:)) ?? .inbox
        case .bookmarks:
            return defaults.string(forKey: storageKey).flatMap(FeedDisplayStyle.init(rawValue:)) ?? fallback
        case .allContent, .section, .list, .feed:
            return ArticlesView.storedStyle(feedKey: pageKey ?? "", traits: traits(in: feedManager))
        }
    }

    @MainActor
    func setStyle(_ style: FeedDisplayStyle?, in feedManager: FeedManager) {
        if let pageKey {
            feedManager.setDisplayStyle(style?.rawValue, forPageKey: pageKey)
        } else if let style {
            UserDefaults.standard.set(style.rawValue, forKey: storageKey)
        } else {
            UserDefaults.standard.removeObject(forKey: storageKey)
        }
    }

    @MainActor
    private func traits(in feedManager: FeedManager) -> FeedKindTraits {
        switch kind {
        case .feed(let feedID):
            let feed = feedManager.feedsByID[feedID]
            return FeedKindTraits(
                isPodcastFeed: feed?.isPodcast ?? false,
                isVideoFeed: feed?.isVideoFeed ?? false,
                preferredStyle: feed?.preferredDisplayStyle,
                isTimelineViewDomain: feed?.isTimelineViewDomain ?? false,
                isFeedCompactViewDomain: feed?.isFeedCompactViewDomain ?? false,
                isFeedViewDomain: feed?.isFeedViewDomain ?? false
            )
        case .section(let section):
            return FeedKindTraits(
                isPodcastFeed: section == .podcasts,
                isVideoFeed: [.youtube, .vimeo, .niconico].contains(section),
                preferredStyle: nil,
                isTimelineViewDomain: false,
                isFeedCompactViewDomain: false,
                isFeedViewDomain: [.x, .fediverse, .bluesky].contains(section)
            )
        default:
            return FeedKindTraits(
                isPodcastFeed: false, isVideoFeed: false, preferredStyle: nil,
                isTimelineViewDomain: false, isFeedCompactViewDomain: false, isFeedViewDomain: false
            )
        }
    }

    @MainActor
    func previewArticles(in feedManager: FeedManager) -> [Article] {
        let limit = 10
        switch kind {
        case .fallback, .search, .allContent:
            return feedManager.articles(limit: limit)
        case .bookmarks:
            return (try? DatabaseManager.shared.bookmarkedArticles(limit: limit)) ?? []
        case .section(let section):
            return feedManager.articles(for: section, limit: limit)
        case .list(let listID):
            guard let list = feedManager.lists.first(where: { $0.id == listID }) else { return [] }
            return feedManager.articles(for: list, limit: limit)
        case .feed(let feedID):
            guard let feed = feedManager.feedsByID[feedID] else { return [] }
            return feedManager.articles(for: feed, limit: limit)
        }
    }

    @MainActor
    func options(
        selection: Binding<FeedDisplayStyle>, previewArticles: [Article], in feedManager: FeedManager
    ) -> BrowserDisplayStyleOptions {
        var options = BrowserDisplayStyleOptions(
            displayStyle: selection,
            hasImages: previewArticles.contains { $0.imageURL != nil },
            pageTitle: title,
            previewArticles: previewArticles
        )
        switch kind {
        case .fallback:
            options.allowedStyles = [.inbox, .compact, .feed]
        case .search:
            options.showsTimeline = false
        case .allContent:
            options.showsTimeline = false
            options.showsPodcast = previewArticles.contains { $0.audioURL != nil }
        case .bookmarks:
            options.showsCards = false
            options.showsScroll = false
        case .section(let section):
            options.showsPodcast = section == .podcasts || previewArticles.contains { $0.audioURL != nil }
        case .list:
            options.showsPodcast = previewArticles.contains { $0.audioURL != nil }
        case .feed(let feedID):
            options.showsPodcast = feedManager.feedsByID[feedID]?.isPodcast == true
                || previewArticles.contains { $0.audioURL != nil }
        }
        return options
    }
}
