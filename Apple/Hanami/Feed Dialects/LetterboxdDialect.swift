import Foundation

public nonisolated enum LetterboxdDialect: FeedDialect {

    private static let spoilerMarkerPattern =
        #"(?i)<p>\s*<em>\s*(This review may contain spoilers\.?)\s*</em>\s*</p>"#

    private static let leadPosterParagraphPattern =
        #"(?is)^\s*<p>\s*<img\b[^>]*>\s*</p>\s*"#

    nonisolated(unsafe) private static let portraitDimensionRegex =
        /-0-(\d{2,4})-0-(\d{2,4})-crop\./

    public static func isFeedURL(_ feedURL: String) -> Bool {
        guard let host = URL(string: feedURL)?.host?.lowercased() else { return false }
        return host == "letterboxd.com" || host == "www.letterboxd.com"
    }

    public static func isPortraitPosterURL(_ urlString: String?) -> Bool {
        guard let urlString, !urlString.isEmpty else { return false }
        if let match = urlString.firstMatch(of: portraitDimensionRegex),
           let width = Double(match.1),
           let height = Double(match.2),
           width > 0, height > 0 {
            return (width / height) <= 0.78
        }
        return false
    }

    public static func hidesWatchedKey(forFeedID feedID: Int64) -> String {
        "hideWatched-\(feedID)"
    }

    static func isWatchedEntry(_ article: ParsedArticle) -> Bool {
        article.sourceFields["guid"]?.hasPrefix("letterboxd-watch-") == true
    }

    static func matches(feedURL: URL, feed _: ParsedFeed) -> Bool {
        let host = feedURL.host?.lowercased()
        return host == "letterboxd.com" || host == "www.letterboxd.com"
    }

    static func enrich(_ feed: ParsedFeed, feedURL _: URL, feedID: Int64) async -> ParsedFeed {
        guard UserDefaults.standard.bool(forKey: hidesWatchedKey(forFeedID: feedID)) else { return feed }
        var filtered = feed
        filtered.articles = feed.articles.filter { !isWatchedEntry($0) }
        return filtered
    }

    static func refine(_ article: ParsedArticle, feedURL _: URL) -> ParsedArticle {
        var refined = article
        let filmTitle = nonEmptyField("letterboxd:filmTitle", in: article)
        let filmYear = nonEmptyField("letterboxd:filmYear", in: article)
        let memberRating = nonEmptyField("letterboxd:memberRating", in: article).flatMap(Double.init)
        let memberLike = article.sourceFields["letterboxd:memberLike"] == "Yes"
        let rewatch = article.sourceFields["letterboxd:rewatch"] == "Yes"
        let watchedDate = nonEmptyField("letterboxd:watchedDate", in: article)

        if filmTitle != nil || filmYear != nil || memberRating != nil || memberLike || rewatch || watchedDate != nil {
            refined.filmMetadata = LetterboxdFilmMetadata(
                filmTitle: filmTitle,
                filmYear: filmYear,
                memberRating: memberRating,
                memberLike: memberLike,
                rewatch: rewatch,
                watchedDate: watchedDate
            )
        }

        if memberLike { refined.title += " ♥" }
        if rewatch { refined.title += " ↻" }

        let sourceHTML = refined.content ?? article.descriptionHTML
        if refined.imageURL == nil, let sourceHTML {
            refined.imageURL = FeedDialectText.imageURLs(inHTML: sourceHTML).first
        }

        let cleanedHTML = sourceHTML.map { stripLeadPosterParagraph(from: $0, posterURL: refined.imageURL) }

        if let cleanedHTML,
           let regex = try? NSRegularExpression(pattern: spoilerMarkerPattern),
           let match = regex.firstMatch(in: cleanedHTML, range: NSRange(cleanedHTML.startIndex..., in: cleanedHTML)),
           let fullRange = Range(match.range, in: cleanedHTML),
           let labelRange = Range(match.range(at: 1), in: cleanedHTML) {
            let label = String(cleanedHTML[labelRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            let before = String(cleanedHTML[..<fullRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            let after = String(cleanedHTML[fullRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            let spoilerBlock = "<details class=\"sakura-spoiler\"><summary>\(FeedDialectText.escaped(label))</summary>\(after)</details>"
            refined.content = before.isEmpty ? spoilerBlock : "\(before)\(spoilerBlock)"
            refined.summary = "{{SPOILER}}\(ArticleMarker.escape(label)){{/SPOILER}}"
        } else if let cleanedHTML {
            refined.content = cleanedHTML.isEmpty ? nil : cleanedHTML
            refined.summary = cleanedHTML.isEmpty
                ? nil
                : FeedDialectText.summary(fromHTML: cleanedHTML, baseURL: URL(string: article.url))
        }
        return refined
    }

    private static func nonEmptyField(_ key: String, in article: ParsedArticle) -> String? {
        guard let value = article.sourceFields[key]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else { return nil }
        return value
    }

    private static func stripLeadPosterParagraph(from html: String, posterURL: String?) -> String {
        guard posterURL != nil,
              let regex = try? NSRegularExpression(pattern: leadPosterParagraphPattern),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let range = Range(match.range, in: html) else {
            return html
        }
        return String(html[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
