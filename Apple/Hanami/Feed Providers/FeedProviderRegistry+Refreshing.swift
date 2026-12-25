import Foundation

public extension FeedProviderRegistry {

    nonisolated(unsafe) static let refreshable: [any WebFeedProvider.Type] = [
        XProvider.self,
        InstagramProvider.self,
        YouTubePlaylistProvider.self,
        BlueskyProvider.self,
        RedditProvider.self,
        TelegramProvider.self,
        AppStoreProvider.self,
        PlayStoreProvider.self,
        PixivProvider.self,
        DMMProvider.self,
        DLsiteProvider.self,
        NetflixProvider.self,
        MastodonProvider.self,
        MailProvider.self
    ]

    static func refreshableProvider(forFeedURL url: String) -> (any WebFeedProvider.Type)? {
        refreshable.first { $0.matchesFeedURL(url) }
    }
}
