import SwiftUI
import Hanami

extension AddFeedView {

    func normalizeURL(_ input: String) -> String {
        if input.hasPrefix("http://") || input.hasPrefix("https://") {
            return input
        }
        return "https://" + input
    }

    func extractDomain(from input: String) -> String {
        var cleaned = input
            .replacingOccurrences(of: "https://", with: "")
            .replacingOccurrences(of: "http://", with: "")
        if let slashIndex = cleaned.firstIndex(of: "/") {
            cleaned = String(cleaned[cleaned.startIndex..<slashIndex])
        }
        return cleaned
    }

    func addSuggestedFeed(_ site: SuggestedSite) {
        guard !addingURLs.contains(site.feedUrl),
              !addedURLs.contains(site.feedUrl) else { return }
        Task {
            addingURLs.insert(site.feedUrl)
            defer { addingURLs.remove(site.feedUrl) }
            let inferredSiteURL = FeedProviderRegistry.inferredSiteURL(forFeedURL: site.feedUrl) ?? ""
            do {
                _ = try await feedManager.addFeedFetchingMetadata(
                    url: site.feedUrl,
                    title: site.title,
                    siteURL: inferredSiteURL
                )
                addedURLs.insert(site.feedUrl)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func addStarterPack(_ topic: SuggestedTopic) {
        let subscribedURLs = Set(feedManager.feeds.map(\.url))
        let sitesToAdd = topic.starterPackSites.filter { site in
            !addingURLs.contains(site.feedUrl)
                && !addedURLs.contains(site.feedUrl)
                && !subscribedURLs.contains(site.feedUrl)
        }
        guard !sitesToAdd.isEmpty else { return }
        Task {
            for site in sitesToAdd {
                addingURLs.insert(site.feedUrl)
            }
            defer {
                for site in sitesToAdd {
                    addingURLs.remove(site.feedUrl)
                }
            }
            for site in sitesToAdd {
                let inferredSiteURL = FeedProviderRegistry.inferredSiteURL(forFeedURL: site.feedUrl) ?? ""
                do {
                    _ = try await feedManager.addFeedFetchingMetadata(
                        url: site.feedUrl,
                        title: site.title,
                        siteURL: inferredSiteURL
                    )
                    addedURLs.insert(site.feedUrl)
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
}
