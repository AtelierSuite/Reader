import Hanami
import SwiftUI

enum Integration: String, CaseIterable, Identifiable {
    case webFeeds, podcasts, mail, bluesky, instagram, pixiv, substack, x, youtube

    var id: String { rawValue }

    var title: String {
        switch self {
        case .webFeeds: IntegrationText.string("Petal")
        case .podcasts: IntegrationText.string("Podcast")
        case .mail: IntegrationText.string("Mail")
        case .bluesky: IntegrationText.string("Bluesky")
        case .instagram: IntegrationText.string("Instagram")
        case .pixiv: IntegrationText.string("Pixiv")
        case .substack: IntegrationText.string("Substack")
        case .x: IntegrationText.string("X")
        case .youtube: IntegrationText.string("YouTube")
        }
    }

    var fallbackSymbolName: String {
        switch self {
        case .webFeeds: "wand.and.stars"
        case .podcasts: "headphones"
        case .mail: "envelope"
        case .pixiv: "paintbrush.pointed"
        default: "app.dashed"
        }
    }

    /// The service whose app icon stands for it; Web Feeds and Podcasts have none.
    var feedSection: FeedSection? {
        switch self {
        case .webFeeds, .podcasts, .mail, .pixiv: nil
        case .bluesky: .bluesky
        case .instagram: .instagram
        case .substack: .substack
        case .x: .x
        case .youtube: .youtube
        }
    }
}

enum IntegrationText {
    static func string(_ key: String) -> String {
        String(localized: String.LocalizationValue(key), table: "Integrations")
    }
}
