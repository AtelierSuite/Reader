import Foundation

nonisolated enum LetterboxdDialect: FeedDialect {

    private static let spoilerMarkerPattern =
        #"(?i)<p>\s*<em>\s*(This review may contain spoilers\.?)\s*</em>\s*</p>"#

    static func matches(feedURL: URL, feed _: ParsedFeed) -> Bool {
        feedURL.host?.lowercased() == "letterboxd.com"
    }

    static func refine(_ article: ParsedArticle, feedURL _: URL) -> ParsedArticle {
        var refined = article
        if article.sourceFields["letterboxd:memberLike"] == "Yes" { refined.title += " ♥" }
        if article.sourceFields["letterboxd:rewatch"] == "Yes" { refined.title += " ↻" }
        let rawHTML = refined.content ?? article.descriptionHTML
        if let rawHTML,
           let regex = try? NSRegularExpression(pattern: spoilerMarkerPattern),
           let match = regex.firstMatch(in: rawHTML, range: NSRange(rawHTML.startIndex..., in: rawHTML)),
           let fullRange = Range(match.range, in: rawHTML),
           let labelRange = Range(match.range(at: 1), in: rawHTML) {
            let label = String(rawHTML[labelRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            let before = String(rawHTML[..<fullRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            let after = String(rawHTML[fullRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            let spoilerBlock = "<details class=\"sakura-spoiler\"><summary>\(FeedDialectText.escaped(label))</summary>\(after)</details>"
            refined.content = before.isEmpty ? spoilerBlock : "\(before)\(spoilerBlock)"
            refined.summary = "{{SPOILER}}\(ArticleMarker.escape(label)){{/SPOILER}}"
        } else if refined.content == nil {
            refined.content = article.descriptionHTML
        }
        return refined
    }
}
