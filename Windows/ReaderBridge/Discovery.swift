import Foundation
import Hanami

/// Finds the feeds a URL or site offers, the way the Add Feed sheet does.
enum Discovery {

    static func feeds(for input: String) async -> [DiscoveredFeed] {
        guard let urlString = normalized(input), let url = URL(string: urlString) else { return [] }
        var results: [DiscoveredFeed] = []
        if let feed = await directFeed(url) {
            results.append(feed)
        }
        results += await FeedDiscovery.shared.discoverFeeds(fromPageURL: url)
        if results.isEmpty, !FeedDiscovery.isSingleFeedLink(url), let host = url.host {
            results += await FeedDiscovery.shared.discoverFeeds(forDomain: host)
        }
        var seenURLs = Set<String>()
        return results
            .filter { seenURLs.insert($0.url).inserted }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    static func normalized(_ input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(" ") else { return nil }
        if trimmed.contains("://") { return trimmed }
        return "https://" + trimmed
    }

    private static func directFeed(_ url: URL) async -> DiscoveredFeed? {
        guard RedditWebFeedURL(url: url) == nil else { return nil }
        let fetchURL = RedirectDomains.redirectedURL(url)
        guard let (data, response) = try? await URLSession.shared.data(for: .sakura(url: fetchURL)),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let parsed = FeedParser.parse(data: data) else { return nil }
        return DiscoveredFeed(
            title: parsed.title.isEmpty ? (url.host ?? url.absoluteString) : parsed.title,
            url: url.absoluteString,
            siteURL: parsed.siteURL.isEmpty ? url.absoluteString : parsed.siteURL
        )
    }
}
