import Foundation

nonisolated enum SlashdotDialect: FeedDialect {

    static func matches(feedURL: URL, feed _: ParsedFeed) -> Bool {
        guard let host = feedURL.host?.lowercased() else { return false }
        return host == "slashdot.org" || host.hasSuffix(".slashdot.org")
    }

    static func refine(_ article: ParsedArticle, feedURL _: URL) -> ParsedArticle {
        var refined = article
        refined.usesPageImage = false
        if refined.imageURL?.contains("/sd/topics/") == true {
            refined.imageURL = nil
        }
        if let summary = refined.summary {
            let trimmed = summary
                .replacing(#/\s*\[Read more of this story\]\([^)]+\)\s*at Slashdot\.?\s*$/#, with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            refined.summary = trimmed.isEmpty ? nil : trimmed
        }
        return refined
    }
}
