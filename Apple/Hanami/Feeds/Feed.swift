import Foundation

public nonisolated struct Feed: Identifiable, Hashable, Sendable {
    public let id: Int64
    public var title: String
    public var url: String
    public var siteURL: String
    public var feedDescription: String
    public var iconURL: String?
    public var lastFetched: Date?
    public var category: String?
    public var isPodcast: Bool
    public var isMuted: Bool
    public var notifiesNewContent: Bool = false
    public var customIconURL: String?
    public var acronymIcon: Data?
    /// `true` when the user has manually edited the feed's title; refreshes must not overwrite it.
    public var isTitleCustomized: Bool
    /// Cached result of probing the feed's host for Fediverse `.well-known`
    /// endpoints. `nil` means the probe has not run yet.
    public var isFediverse: Bool?
    /// Stable identifier keying this feed's CloudKit record across devices.
    /// `nil` until assigned at insert or backfilled when sync starts.
    public var syncID: String?
    public var refreshError: FeedUnavailableReason? = nil

    public var domain: String {
        FeedDerivedValues.shared.domain(siteURL: siteURL, fetchURL: fetchURL)
    }

    public var displayDomain: String {
        guard isMailFeed else { return domain }
        return siteURL.isEmpty ? MailProvider.inferredSiteURL(fromFeedURL: url) ?? "" : siteURL
    }

    /// The URL to fetch RSS from, with any `substack-feed://` marker stripped.
    public var fetchURL: String {
        SubstackAuth.unwrap(url)
    }

    public var isSubstackFeed: Bool {
        if SubstackAuth.isWrappedFeedURL(url) { return true }
        let host = (URL(string: url)?.host ?? "").lowercased()
        return host.hasSuffix(".substack.com")
    }

    public var isVideoFeed: Bool {
        DisplayStyleSetDomains.style(for: domain) == .video
    }

    public var isXFeed: Bool {
        XProvider.isFeedURL(url)
    }

    public var isInstagramFeed: Bool {
        InstagramProvider.isFeedURL(url)
    }

    public var isYouTubePlaylistFeed: Bool {
        YouTubePlaylistProvider.isFeedURL(url)
    }

    public var isMailFeed: Bool {
        MailProvider.isFeedURL(url)
    }

    /// The stored URL is a provider pseudo-scheme, so the site URL is what users see and it can't be edited.
    public var hasProviderSchemeURL: Bool {
        Feed.isProviderSchemeURL(url)
    }

    public func editedURL(_ input: String) -> String {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !hasProviderSchemeURL, !PetalRecipe.isPetalFeedURL(url),
              value.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil,
              value.range(of: "%(?![a-fA-F0-9]{2})", options: .regularExpression) == nil,
              let address = URL(string: value, encodingInvalidCharacters: !value.utf8.allSatisfy { $0 < 128 }),
              ["http", "https"].contains(address.scheme?.lowercased()),
              let host = address.host, !host.isEmpty else { return url }
        return isSubstackFeed ? SubstackAuth.wrap(value) : value
    }

    public static func isProviderSchemeURL(_ url: String) -> Bool {
        XProvider.isFeedURL(url) || InstagramProvider.isFeedURL(url)
            || YouTubePlaylistProvider.isFeedURL(url) || AppStoreProvider.isFeedURL(url)
            || PlayStoreProvider.isFeedURL(url)
            || PixivProvider.isFeedURL(url) || BlueskyFeedTarget.isFeedURL(url)
            || DMMProvider.isFeedURL(url)
            || DLsiteProvider.isFeedURL(url) || NetflixProvider.isFeedURL(url)
            || MastodonProvider.isFeedURL(url)
            || MailProvider.isFeedURL(url)
    }

    /// The style a provider feed opens in unless the user picks another.
    public var preferredDisplayStyle: FeedDisplayStyle? {
        if isInstagramFeed || PixivFeedTarget(feedURL: url)?.works == .illustManga { return .photos }
        if DMMProvider.isFeedURL(url) || DLsiteProvider.isFeedURL(url) { return .masonry }
        return nil
    }

    public var isFeedViewDomain: Bool {
        isXFeed || isInstagramFeed
            || DisplayStyleSetDomains.style(for: domain) == .feed
            || hasMastodonFeedURL
            || isFediverseFeed
    }

    public var isFeedCompactViewDomain: Bool {
        DisplayStyleSetDomains.style(for: domain) == .feedCompact || isLemmyFeed
    }

    /// Lemmy posts are headlines with a link, like Reddit's, so they read better compact than as fediverse posts.
    public var isLemmyFeed: Bool {
        URL(string: fetchURL).map(LemmyDialect.isFeedURL) ?? false
    }

    public var isLetterboxdFeed: Bool {
        LetterboxdDialect.isFeedURL(fetchURL)
    }

    public var isTimelineViewDomain: Bool {
        DisplayStyleSetDomains.style(for: domain) == .timeline
    }

    public var isRedditFeed: Bool {
        let host = domain.lowercased()
        return host == "reddit.com" || host.hasSuffix(".reddit.com")
    }

    public var isHackerNewsFeed: Bool {
        let host = domain.lowercased()
        return host == HackerNewsProvider.host || host.hasSuffix(".\(HackerNewsProvider.host)")
    }

    public var isNoteFeed: Bool {
        let host = domain.lowercased()
        return host == "note.com" || host.hasSuffix(".note.com")
    }

    public var isYouTubeFeed: Bool {
        let host = domain.lowercased()
        return host == "youtube.com" || host.hasSuffix(".youtube.com")
            || host == "youtu.be" || host.hasSuffix(".youtu.be")
            || isYouTubePlaylistFeed
    }

    public var isVimeoFeed: Bool {
        let host = domain.lowercased()
        return host == "vimeo.com" || host.hasSuffix(".vimeo.com")
    }

    public var isNiconicoFeed: Bool {
        let host = domain.lowercased()
        return host == "nicovideo.jp" || host.hasSuffix(".nicovideo.jp")
    }

    public var isBlueskyFeed: Bool {
        let host = domain.lowercased()
        return host == "bsky.app" || host.hasSuffix(".bsky.app")
    }

    /// Hosts that are known to belong to the Fediverse without needing a probe,
    /// used as the fast-path before the cached `isFediverse` flag and any
    /// network detection.
    public var isKnownFediverseHost: Bool {
        if hasMastodonFeedURL { return true }
        let host = domain.lowercased()
        return Feed.knownFediverseHosts.contains(where: { host == $0 || host.hasSuffix(".\($0)") })
    }

    private static let knownFediverseHosts: Set<String> = [
        "mastodon.social",
        "mastodon.online",
        "mastodon.world",
        "mstdn.social",
        "mstdn.jp",
        "fosstodon.org",
        "hachyderm.io",
        "infosec.exchange",
        "techhub.social",
        "mas.to",
        "pixelfed.social",
        "pixelfed.tokyo",
        "pixelfed.art"
    ]

    public var isFediverseFeed: Bool {
        if isKnownFediverseHost { return true }
        return isFediverse == true
    }

    /// True when this feed is served by a `ResearchFeedProvider` (e.g. arXiv).
    /// Used to exclude paper feeds from the headline summary pool.
    public var isResearchFeed: Bool {
        guard let provider = FeedProviderRegistry.provider(forFeedURL: url) else { return false }
        return provider is any ResearchFeedProvider.Type
    }

    public var isCircleIcon: Bool {
        FeedIconCircleDomains.shouldUseCircleIcon(feedDomain: domain)
    }

    public var isPhotoViewDomain: Bool {
        DisplayStyleSetDomains.style(for: domain) == .photos
    }

    public var isSocialFeed: Bool {
        isXFeed || isInstagramFeed || isRedditFeed || isNoteFeed
            || isFeedViewDomain || isPhotoViewDomain
    }

    /// Feeds whose refresh path walks pages or runs a custom recipe.
    public var isSlowRefreshFeed: Bool {
        isXFeed || isInstagramFeed || isYouTubePlaylistFeed || isRedditFeed
            || PetalRecipe.isPetalFeedURL(url)
    }

    public var isOPMLPortable: Bool {
        Feed.isOPMLPortableURL(url)
    }

    public static func isOPMLPortableURL(_ url: String) -> Bool {
        if XProvider.isFeedURL(url) { return false }
        if InstagramProvider.isFeedURL(url) { return false }
        if url == BlueskyFeedTarget.following.feedURL { return false }
        if PetalRecipe.isPetalFeedURL(url) { return false }
        if MailProvider.isFeedURL(url) { return false }
        return true
    }

    public var feedSection: FeedSection {
        FeedDerivedValues.shared.section(for: self) { $0.computedFeedSection }
    }

    private var computedFeedSection: FeedSection {
        if isPodcast { return .podcasts }
        if isXFeed { return .x }
        if isYouTubeFeed { return .youtube }
        if isInstagramFeed { return .instagram }
        if isVimeoFeed { return .vimeo }
        if isNiconicoFeed { return .niconico }
        if isBlueskyFeed { return .bluesky }
        if isFediverseFeed { return .fediverse }
        if isRedditFeed { return .reddit }
        if isNoteFeed { return .note }
        if isSubstackFeed { return .substack }
        if AppStoreProvider.isFeedURL(url) { return .appStore }
        if PlayStoreProvider.isFeedURL(url) { return .playStore }
        if DMMProvider.isFeedURL(url) { return .dmm }
        if DLsiteProvider.isFeedURL(url) { return .dlsite }
        if NetflixProvider.isFeedURL(url) { return .netflix }
        if PixivProvider.isFeedURL(url) { return .pixiv }
        if TelegramProvider.isFeedURL(url) { return .telegram }
        if MailProvider.isFeedURL(url) { return .mail }
        if hasHost("tumblr.com") { return .tumblr }
        if hasHost("github.com") { return .github }
        if hasHost(HackerNewsProvider.host) { return .hackerNews }
        if hasHost("qiita.com") { return .qiita }
        if hasHost("zenn.dev") { return .zenn }
        return .feeds
    }

    private func hasHost(_ host: String) -> Bool {
        let domain = domain.lowercased()
        return domain == host || domain.hasSuffix(".\(host)")
    }

    /// Detects unlisted Mastodon instances via the /@username.rss URL pattern.
    private var hasMastodonFeedURL: Bool {
        if MastodonProvider.isFeedURL(url) { return true }
        guard let urlObj = URL(string: url) else { return false }
        let path = urlObj.path
        return path.hasPrefix("/@") && path.hasSuffix(".rss")
    }
}
