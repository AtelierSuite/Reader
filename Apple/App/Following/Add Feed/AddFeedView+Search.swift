import SwiftUI
import Hanami

extension AddFeedView {

    func searchFeeds() {
        isURLFieldFocused = false
        isSearching = true
        errorMessage = nil
        discoveredFeeds = []

        Task {
            var results: [DiscoveredFeed] = []
            var unavailableReason: FeedUnavailableReason?

            let pageURL = URL(string: normalizeURL(session.urlInput))
            if let url = pageURL {
                let directResult = await FeedDiscovery.probeDirectFeed(url: url)
                results.append(contentsOf: directResult.feeds)
                unavailableReason = unavailableReason ?? directResult.unavailableReason

                if results.isEmpty && unavailableReason == nil {
                    let urlResult = await FeedDiscovery.shared.discover(fromPageURL: url)
                    results.append(contentsOf: urlResult.feeds)
                    unavailableReason = unavailableReason ?? urlResult.unavailableReason
                }
            }

            if results.isEmpty && unavailableReason == nil,
               pageURL.map(FeedDiscovery.isSingleFeedLink) != true {
                let domain = extractDomain(from: session.urlInput)
                let domainResult = await FeedDiscovery.shared.discover(forDomain: domain)
                results.append(contentsOf: domainResult.feeds)
                unavailableReason = unavailableReason ?? domainResult.unavailableReason
            }

            var seen = Set<String>()
            results = results.filter { seen.insert($0.url).inserted }

            results.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }

            await MainActor.run {
                withAnimation(.smooth.speed(2.0)) {
                    isSearching = false
                    if results.isEmpty {
                        errorMessage = FeedDiscovery.noFeedsMessage(for: pageURL, reason: unavailableReason)
                    } else {
                        discoveredFeeds = results
                    }
                }
            }
        }
    }
}
