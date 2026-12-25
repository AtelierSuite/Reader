import Foundation

public extension FeedManager {

    func hasMailNewsletterFeed(_ newsletter: MailDiscoveredNewsletter) -> Bool {
        feeds.contains { $0.url == newsletter.feedURL }
    }

    func importMailNewsletters(_ newsletters: [MailDiscoveredNewsletter]) throws {
        var addedURLs: Set<String> = []
        for newsletter in newsletters where !hasMailNewsletterFeed(newsletter) {
            try addFeed(
                url: newsletter.feedURL,
                title: newsletter.title,
                siteURL: newsletter.subtitle,
                description: ""
            )
            addedURLs.insert(newsletter.feedURL)
        }
        let addedFeeds = feeds.filter { addedURLs.contains($0.url) }
        guard !addedFeeds.isEmpty else { return }
        Task {
            await refreshFeeds(scope: "MailImport", feeds: addedFeeds)
        }
    }
}
