import Foundation
import Hanami

/// Hanami's models as the JSON the Windows app reads.
@MainActor
enum Encoding {

    private static let dateFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    static func date(_ date: Date?) -> Any {
        date.map { dateFormatter.string(from: $0) } ?? NSNull()
    }

    static func sidebar(_ manager: FeedManager) -> [String: Any] {
        let feeds = manager.feeds.map { feed($0, in: manager) }
        let sections = FeedSection.allCases.filter { section in
            manager.feeds.contains { $0.feedSection == section }
        }
        let lists = manager.lists.sorted { $0.sortOrder < $1.sortOrder }.map { list -> [String: Any] in
            [
                "id": list.id,
                "name": list.name,
                "icon": list.icon,
                "feedIDs": Array(manager.listFeedIDs[list.id] ?? []),
            ]
        }
        let unread = manager.feeds.reduce(0) { $0 + ($1.isMuted ? 0 : manager.effectiveUnreadCount(forFeedID: $1.id)) }
        return [
            "feeds": feeds,
            "sections": sections.map(\.rawValue),
            "lists": lists,
            "unread": unread,
            "lastRefreshed": date(manager.lastRefreshedAt),
        ]
    }

    static func feed(_ feed: Feed, in manager: FeedManager) -> [String: Any] {
        [
            "id": feed.id,
            "title": feed.title,
            "url": feed.url,
            "siteURL": feed.siteURL,
            "domain": feed.domain,
            "iconURL": iconURL(for: feed) ?? NSNull(),
            "needsIconLookup": needsIconLookup(feed),
            "iconKey": IconLookup.key(for: feed),
            "fediverseIcon": IconLookup.usesFediverseFallback(feed),
            "section": feed.feedSection.rawValue,
            "muted": feed.isMuted,
            "notifies": feed.notifiesNewContent,
            "podcast": feed.isPodcast,
            "openMode": UserDefaults.standard.string(forKey: FeedSyncedSettings.openModeKey(feedID: feed.id)) ?? NSNull(),
            "unread": manager.effectiveUnreadCount(forFeedID: feed.id),
            "refreshError": feed.refreshError?.localizedMessage ?? NSNull(),
        ]
    }

    static func iconURL(for feed: Feed) -> String? {
        if let custom = feed.customIconURL { return custom }
        if IconLookup.usesServiceIcon(feed) { return nil }
        let looked = IconLookup.cached(feed: feed).flatMap { $0 }
        return IconLookup.isProfileBased(feed) ? looked ?? feed.iconURL : feed.iconURL ?? looked
    }

    private static func needsIconLookup(_ feed: Feed) -> Bool {
        guard feed.customIconURL == nil, !IconLookup.usesServiceIcon(feed), IconLookup.cached(feed: feed) == nil else { return false }
        return IconLookup.isProfileBased(feed) || feed.iconURL == nil
    }

    static func article(_ article: Article, in manager: FeedManager) -> [String: Any] {
        [
            "id": article.id,
            "feedID": article.feedID,
            "title": InlineImageMarkup.strippingImages(article.displayTitle),
            "url": article.url,
            "author": article.author.map(InlineImageMarkup.strippingImages) ?? NSNull(),
            "summary": snippet(article.summary ?? article.content),
            "imageURL": article.imageURL ?? NSNull(),
            "published": date(article.publishedDate),
            "read": manager.isRead(article),
            "bookmarked": manager.isBookmarked(article),
            "audioURL": article.audioURL ?? NSNull(),
            "youTube": article.isYouTubeURL,
            "score": article.score ?? NSNull(),
            "commentCount": article.commentCount ?? NSNull(),
            "engagementText": article.formattedEngagementStats ?? NSNull(),
            "portraitPoster": article.usesPortraitPosterLayout,
            "filmTitle": article.filmMetadata?.filmTitle ?? NSNull(),
            "filmYear": article.filmMetadata?.filmYear ?? NSNull(),
            "filmBadges": article.filmMetadata?.formattedBadges ?? NSNull(),
            "watchedDate": article.filmMetadata?.formattedWatchedDate ?? NSNull(),
        ]
    }

    static func discovered(_ feed: DiscoveredFeed) -> [String: Any] {
        ["title": feed.title, "url": feed.url, "siteURL": feed.siteURL]
    }

    nonisolated static func content(text: String, result: ExtractionResult, article: Article) -> [String: Any] {
        [
            "blocks": ContentBlock.parse(text).map(block),
            "author": result.metadata.author ?? article.author ?? NSNull(),
            "paywalled": result.paywalled,
        ]
    }

    nonisolated static func block(_ block: ContentBlock) -> [String: Any] {
        switch block {
        case .text(let text): ["type": "text", "text": text]
        case .image(let url, let link): ["type": "image", "url": url.absoluteString, "link": link?.absoluteString ?? NSNull()]
        case .code(let code): ["type": "code", "text": code]
        case .video(let url, let aspectRatio, let isGIF):
            ["type": "video", "url": url.absoluteString, "aspectRatio": aspectRatio.map { Double($0) } ?? NSNull(), "gif": isGIF]
        case .audio(let url): ["type": "audio", "url": url.absoluteString]
        case .youtube(let videoID): ["type": "youtube", "id": videoID]
        case .xPost(let url): ["type": "link", "url": url.absoluteString]
        case .embed(let provider, let url): ["type": "embed", "provider": provider.rawValue, "url": url.absoluteString]
        case .table(let header, let rows): ["type": "table", "header": header, "rows": rows]
        case .definitionList(let items):
            ["type": "definitions", "items": items.map { ["term": $0.term, "definitions": $0.definitions] }]
        case .math(let latex): ["type": "math", "text": latex]
        case .spoiler(let label, let content):
            ["type": "spoiler", "label": label, "blocks": ContentBlock.parse(content).map(Self.block)]
        }
    }

    /// The first lines of a summary as plain text, for the content list.
    nonisolated static func snippet(_ html: String?) -> String {
        guard let html, !html.isEmpty else { return "" }
        var text = html.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        for (entity, character) in ["&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&nbsp;": " "] {
            text = text.replacingOccurrences(of: entity, with: character)
        }
        text = text.replacingOccurrences(of: "\\{\\{[^}]*\\}\\}", with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        return String(text.prefix(280))
    }
}
