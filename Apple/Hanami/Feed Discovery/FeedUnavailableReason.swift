import Foundation

public nonisolated enum FeedUnavailableReason: String, Sendable, Hashable {
    case hatenaBookmarksPrivate = "hatenaBookmarksPrivate"
    case misskeyFeedsDisallowed = "misskeyFeedsDisallowed"
    case lemmyInstancePrivate = "lemmyInstancePrivate"

    public var localizedMessage: String {
        switch self {
        case .hatenaBookmarksPrivate:
            String(localized: "FeedUnavailable.HatenaBookmarksPrivate", table: "Feeds")
        case .misskeyFeedsDisallowed:
            String(localized: "FeedUnavailable.MisskeyFeedsDisallowed", table: "Feeds")
        case .lemmyInstancePrivate:
            String(localized: "FeedUnavailable.LemmyInstancePrivate", table: "Feeds")
        }
    }
}

public nonisolated struct FeedDiscoveryResult: Sendable {
    public let feeds: [DiscoveredFeed]
    public let unavailableReason: FeedUnavailableReason?

    public init(feeds: [DiscoveredFeed], unavailableReason: FeedUnavailableReason? = nil) {
        self.feeds = feeds
        self.unavailableReason = unavailableReason
    }
}

public nonisolated enum FeedProbeOutcome: Sendable {
    case feed(DiscoveredFeed)
    case httpResponse(statusCode: Int, contentType: String, data: Data)
    case failed
}
