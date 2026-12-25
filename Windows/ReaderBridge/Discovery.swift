import Foundation
import Hanami

/// Finds the feeds a URL or site offers, the way the Add Feed sheet does.
enum Discovery {

    static func discover(for input: String) async -> (feeds: [DiscoveredFeed], error: String?) {
        guard let urlString = normalized(input), let url = URL(string: urlString) else {
            return ([], nil)
        }
        var results: [DiscoveredFeed] = []
        var unavailableReason: FeedUnavailableReason?
        let direct = await FeedDiscovery.probeDirectFeed(url: url)
        results += direct.feeds
        unavailableReason = unavailableReason ?? direct.unavailableReason
        if results.isEmpty && unavailableReason == nil {
            let page = await FeedDiscovery.shared.discover(fromPageURL: url)
            results += page.feeds
            unavailableReason = unavailableReason ?? page.unavailableReason
        }
        if results.isEmpty && unavailableReason == nil,
           !FeedDiscovery.isSingleFeedLink(url), let host = url.host {
            let domain = await FeedDiscovery.shared.discover(forDomain: host)
            results += domain.feeds
            unavailableReason = unavailableReason ?? domain.unavailableReason
        }
        var seenURLs = Set<String>()
        let deduped = results
            .filter { seenURLs.insert($0.url).inserted }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        let error = deduped.isEmpty ? unavailableReason?.localizedMessage : nil
        return (deduped, error)
    }

    static func normalized(_ input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(" ") else { return nil }
        if trimmed.contains("://") { return trimmed }
        return "https://" + trimmed
    }
}
