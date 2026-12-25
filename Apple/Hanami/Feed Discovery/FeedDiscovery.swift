import Foundation

public nonisolated struct DiscoveredFeed: Identifiable, Sendable {
    public let id = UUID()
    public let title: String
    public let url: String
    public let siteURL: String

    public init(title: String, url: String, siteURL: String) {
        self.title = title
        self.url = url
        self.siteURL = siteURL
    }
}

public actor FeedDiscovery {

    public static let shared = FeedDiscovery()

    public let commonPaths = [
        "/feed",
        "/feed/",
        "/rss",
        "/rss/",
        "/rss.xml",
        "/feed.xml",
        "/feed.rss",
        "/feed.json",
        "/atom.xml",
        "/atom",
        "/index.xml",
        "/index.rss",
        "/_rss",
        "/.rss",
        "/feed/atom",
        "/feed/rss2",
        "/feeds/posts/default",
        "/blog/feed",
        "/blog/rss",
        "/blog/feed.xml",
        "/blog/rss.xml",
        "/blog/atom.xml",
        "/blog/index.xml",
        "/?feed=rss2",
        "/?format=rss",
        "/blog?format=rss",
        "/history.rss"
    ]

    public func discoverFeeds(forDomain domain: String) async -> [DiscoveredFeed] {
        await discover(forDomain: domain).feeds
    }

    public func discover(forDomain domain: String) async -> FeedDiscoveryResult {
        var results: [DiscoveredFeed] = []

        let htmlFeeds = await discoverFromHTML(domain: domain)
        results.append(contentsOf: htmlFeeds)

        if results.isEmpty {
            let mastodonFeeds = await MastodonProvider.discoveredFeeds(forDomain: domain)
            results.append(contentsOf: mastodonFeeds)
        }

        if results.isEmpty {
            let probeFeeds = await probeCommonPaths(domain: domain)
            results.append(contentsOf: probeFeeds)
        }

        var seen = Set<String>()
        let uniqueFeeds = results.filter { seen.insert($0.url).inserted }
        if uniqueFeeds.isEmpty, await LemmyDialect.isPrivateInstance(host: domain) {
            return FeedDiscoveryResult(feeds: [], unavailableReason: .lemmyInstancePrivate)
        }
        return FeedDiscoveryResult(feeds: uniqueFeeds)
    }

    public func discoverFeeds(fromPageURL pageURL: URL) async -> [DiscoveredFeed] {
        await discover(fromPageURL: pageURL).feeds
    }

    public func discover(fromPageURL pageURL: URL) async -> FeedDiscoveryResult {
        if DLsiteProvider.isWorkPageURL(pageURL) {
            return FeedDiscoveryResult(feeds: await DLsiteProvider.discoveredFeeds(forWorkPageURL: pageURL))
        }
        let dmmWorkFeeds = await DMMProvider.discoveredFeeds(forWorkPageURL: pageURL)
        if !dmmWorkFeeds.isEmpty { return FeedDiscoveryResult(feeds: dmmWorkFeeds) }
        let socialResult = await detectSocialMediaFeedResult(url: pageURL)
        if !socialResult.feeds.isEmpty || socialResult.unavailableReason != nil {
            return socialResult
        }
        if Self.isSingleFeedLink(pageURL) { return FeedDiscoveryResult(feeds: []) }

        let siteResult = await discoverSiteFeedsResult(for: pageURL)
        if !siteResult.feeds.isEmpty || siteResult.unavailableReason != nil {
            return siteResult
        }

        let feeds = await discoverFromHTML(url: pageURL)
        if !feeds.isEmpty { return FeedDiscoveryResult(feeds: feeds) }

        if let rssFeed = await probeRSSSuffix(for: pageURL) {
            return FeedDiscoveryResult(feeds: [rssFeed])
        }

        let mastodonFeeds = await MastodonProvider.discoveredFeeds(forPageURL: pageURL)
        if !mastodonFeeds.isEmpty { return FeedDiscoveryResult(feeds: mastodonFeeds) }

        return FeedDiscoveryResult(feeds: await probeCommonPaths(domain: pageURL.host ?? ""))
    }
}
