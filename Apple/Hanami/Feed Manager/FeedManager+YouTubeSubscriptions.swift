import Foundation

public extension FeedManager {

    func hasYouTubeSubscriptionFeed(_ subscription: YouTubeSubscription) -> Bool {
        feeds.contains { $0.url == subscription.feedURL }
    }

    @discardableResult
    func importYouTubeSubscriptions(_ subscriptions: [YouTubeSubscription]) throws -> Int {
        try importPortableFeeds(
            subscriptions.map { subscription in
                OPMLFeed(
                    title: subscription.title,
                    xmlURL: subscription.feedURL,
                    htmlURL: subscription.channelURL,
                    description: "",
                    category: nil
                )
            },
            overwrite: false
        )
    }
}
