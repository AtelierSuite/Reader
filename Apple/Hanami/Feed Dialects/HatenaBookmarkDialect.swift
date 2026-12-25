import Foundation

public nonisolated enum HatenaBookmarkDialect: FeedDialect {

    public static let host = "b.hatena.ne.jp"

    static let reservedUserNames: Set<String> = [
        "hotentry", "entrylist", "entry", "q", "search", "site", "ranking", "help", "guide", "api",
        "my", "users", "t", "keyword", "news", "topics", "dictionary"
    ]

    public static func isUserBookmarkFeedURL(_ url: URL) -> Bool {
        guard url.host?.lowercased() == host else { return false }
        let segments = url.pathComponents.filter { $0 != "/" }
        guard segments.count == 2,
              segments[1].lowercased() == "bookmark.rss",
              !reservedUserNames.contains(segments[0].lowercased()),
              !segments[0].contains(".") else { return false }
        return true
    }

    public static func isPrivateResponse(statusCode: Int, contentType: String, data: Data) -> Bool {
        guard statusCode == 200 else { return false }
        let loweredContentType = contentType.lowercased()
        let head = (String(bytes: data.prefix(1024), encoding: .isoLatin1) ?? "").lowercased()
        if head.contains("<rss") || head.contains("<feed") || head.contains("<rdf:rdf") {
            return false
        }
        return loweredContentType.contains("html") || head.contains("<!doctype html") || head.contains("<html")
    }

    static func matches(feedURL: URL, feed _: ParsedFeed) -> Bool {
        feedURL.host?.lowercased() == host
    }

    /// The feed's own content is a favicon, a cropped thumbnail and bookmark badges, so the linked page is read instead.
    static func refine(_ article: ParsedArticle, feedURL _: URL) -> ParsedArticle {
        var refined = article
        refined.content = nil
        refined.carouselImageURLs = []
        refined.imageURL = article.sourceFields["hatena:imageurl"].flatMap { $0.isEmpty ? nil : $0 }
        if refined.author == nil, let count = article.sourceFields["hatena:bookmarkcount"], !count.isEmpty {
            refined.author = "\(count) users"
        }
        return refined
    }
}
