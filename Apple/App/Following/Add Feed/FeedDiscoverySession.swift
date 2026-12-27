import Foundation
import Hanami
import Observation

/// Finds the feeds behind an address and subscribes to them: the address as
/// a feed first, then the page's links, then the whole domain.
@Observable
final class FeedDiscoverySession {

    private(set) var urlString: String
    private(set) var hasSearched = false
    private(set) var discoveredFeeds: [DiscoveredFeed] = []
    private(set) var isSearching = false
    private(set) var errorMessage: String?
    private(set) var gateMessage: String?
    private(set) var addingURLs: Set<String> = []
    private(set) var addedURLs: Set<String> = []

    init(urlString: String) {
        self.urlString = urlString
    }

    func search(_ input: String) async {
        gateMessage = nil
        guard let normalized = BrowserAddressInput.normalizedURLString(from: input) else {
            errorMessage = String(localized: "AddFeed.InvalidURL", table: "Feeds")
            discoveredFeeds = []
            hasSearched = true
            return
        }
        urlString = normalized
        hasSearched = true
        isSearching = true
        defer { isSearching = false }
        var results: [DiscoveredFeed] = []
        var unavailableReason: FeedUnavailableReason?
        if let url = URL(string: urlString) {
            let direct = await FeedDiscovery.probeDirectFeed(url: url)
            results += direct.feeds
            unavailableReason = unavailableReason ?? direct.unavailableReason
            if results.isEmpty && unavailableReason == nil {
                let pageResult = await FeedDiscovery.shared.discover(fromPageURL: url)
                results += pageResult.feeds
                unavailableReason = unavailableReason ?? pageResult.unavailableReason
            }
            if results.isEmpty && unavailableReason == nil,
               !FeedDiscovery.isSingleFeedLink(url), let host = url.host() {
                let domainResult = await FeedDiscovery.shared.discover(forDomain: host)
                results += domainResult.feeds
                unavailableReason = unavailableReason ?? domainResult.unavailableReason
            }
        }
        var seenURLs = Set<String>()
        discoveredFeeds = results
            .filter { seenURLs.insert($0.url).inserted }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        errorMessage = discoveredFeeds.isEmpty
            ? FeedDiscovery.noFeedsMessage(for: URL(string: urlString), reason: unavailableReason)
            : nil
    }

    func canAdd(_ feed: DiscoveredFeed) -> Bool {
        if XProvider.isFeedURL(feed.url) {
            return XProvider.isEnabled
        }
        if InstagramProvider.isFeedURL(feed.url) {
            return InstagramProvider.isEnabled
        }
        return true
    }

    func add(_ feed: DiscoveredFeed, to feedManager: FeedManager) async {
        guard canAdd(feed), !addingURLs.contains(feed.url), !addedURLs.contains(feed.url) else { return }
        addingURLs.insert(feed.url)
        defer { addingURLs.remove(feed.url) }
        gateMessage = nil
        if case .failure(let error) = await AdultContentGate.authorizeInForeground(feedURL: feed.url) {
            gateMessage = error.localizedMessage
            return
        }
        do {
            _ = try await feedManager.addFeedFetchingMetadata(url: feed.url, title: feed.title, siteURL: feed.siteURL)
            addedURLs.insert(feed.url)
        } catch {
            gateMessage = error.localizedDescription
        }
    }
}
