import Foundation

public nonisolated extension HTMLContentExtractor {

    // MARK: - Placeholder Conversion

    static func convertPlaceholdersToMarkdown(_ text: String) -> String {
        var result = text
        result = result.replacingOccurrences(of: supOpenPlaceholder, with: "{{SUP}}")
        result = result.replacingOccurrences(of: supClosePlaceholder, with: "{{/SUP}}")
        result = result.replacingOccurrences(of: subOpenPlaceholder, with: "{{SUB}}")
        result = result.replacingOccurrences(of: subClosePlaceholder, with: "{{/SUB}}")
        result = result.replacingOccurrences(of: imgOpenPlaceholder, with: "{{IMG}}")
        result = result.replacingOccurrences(of: imgClosePlaceholder, with: "{{/IMG}}")
        result = result.replacingOccurrences(of: inlineImgOpenPlaceholder, with: InlineImageMarkup.openMarker)
        result = result.replacingOccurrences(of: inlineImgClosePlaceholder, with: InlineImageMarkup.closeMarker)
        result = result.replacingOccurrences(of: imgLinkOpenPlaceholder, with: "{{IMGLINK}}")
        result = result.replacingOccurrences(of: imgLinkClosePlaceholder, with: "{{/IMGLINK}}")
        result = result.replacingOccurrences(of: rubyOpenPlaceholder, with: RubyMarkup.openMarker)
        result = result.replacingOccurrences(of: rubyReadingPlaceholder, with: RubyMarkup.readingMarker)
        result = result.replacingOccurrences(of: rubyClosePlaceholder, with: RubyMarkup.closeMarker)
        return composeInlineFormatting(result)
    }

    // MARK: - Utility

    private static let supSubRegex = try? NSRegularExpression(
        pattern: #"\{\{(SUP|SUB)\}\}(.+?)\{\{/(SUP|SUB)\}\}"#
    )

    private static let markdownLinkPatternRegex = try? NSRegularExpression(
        pattern: #"\[([^\]]+)\]\(([^)]+)\)"#
    )

    private static let separatorLineRegex = try? NSRegularExpression(
        pattern: #"(?m)^[ \t]*(?:-{3,}|={3,}|(?:\\?_){3,}|(?:\\?\*){3,})[ \t]*$"#
    )

    private static let bulletOnlyLineRegex = try? NSRegularExpression(
        pattern: #"(?m)^[ \t]*[\|\·•‣▪▫◦▶›»→・、,]+[ \t]*$"#
    )

    private static let formattingOnlyLineRegex = try? NSRegularExpression(
        pattern: #"(?m)^[ \t]*(?:\*{1,3}|_{1,3})[ \t]*(?:\*{1,3}|_{1,3})?[ \t]*$"#
    )

    private static let anchorTagRegex = try? NSRegularExpression(
        pattern: #"<a\b[^>]*>([\s\S]+?)</a>"#,
        options: .caseInsensitive
    )

    private static let singleMarkdownLinkRegex = try? NSRegularExpression(
        pattern: #"^\[((?:[^\]\\]|\\.)+)\]\([^)\s]+\)$"#
    )

    /// Removes sup/sub markers whose content contains an invalid URL.
    static func stripInvalidURLSupSub(_ text: String) -> String {
        guard text.contains("{{SUP}}") || text.contains("{{SUB}}"),
              let regex = supSubRegex else { return text }
        var result = text
        let nsText = result as NSString
        let matches = regex.matches(in: result, range: NSRange(location: 0, length: nsText.length))
        for match in matches.reversed() {
            let content = nsText.substring(with: match.range(at: 2))
            if let linkRegex = markdownLinkPatternRegex,
               let linkMatch = linkRegex.firstMatch(
                in: content, range: NSRange(location: 0, length: (content as NSString).length)
               ) {
                let urlString = (content as NSString).substring(with: linkMatch.range(at: 2))
                if urlString.hasPrefix("#") { continue }
                if URL(string: urlString) == nil {
                    result = (result as NSString).replacingCharacters(in: match.range, with: "")
                }
            } else if content.hasPrefix("http://") || content.hasPrefix("https://")
                        || content.hasPrefix("//") {
                if URL(string: content) == nil {
                    result = (result as NSString).replacingCharacters(in: match.range, with: "")
                }
            }
        }
        return result
    }

    /// Collapses empty, formatting-only, or separator-only lines in extracted text.
    static func compactWhitespace(in text: String) -> String {
        mapOutsideCodeSpans(in: text) { segment in
            compactWhitespaceOutsideCode(in: segment)
        }.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func compactWhitespaceOutsideCode(in text: String) -> String {
        var result = text
        if let regex = separatorLineRegex {
            result = regex.stringByReplacingMatches(
                in: result,
                range: NSRange(location: 0, length: (result as NSString).length),
                withTemplate: ""
            )
        }
        if let regex = bulletOnlyLineRegex {
            result = regex.stringByReplacingMatches(
                in: result,
                range: NSRange(location: 0, length: (result as NSString).length),
                withTemplate: ""
            )
        }
        if let regex = formattingOnlyLineRegex {
            result = regex.stringByReplacingMatches(
                in: result,
                range: NSRange(location: 0, length: (result as NSString).length),
                withTemplate: ""
            )
        }
        return collapseExcessNewlines(in: result)
    }

    /// Link texts used by partial-feed CTAs at the end of an item
    /// (Ars Technica's "Read full article" / "Comments" pair, etc.).
    /// Compared case-insensitively against the trimmed Markdown link text.
    private static let trailingFeedCTATexts: Set<String> = [
        "read full article",
        "read full story",
        "read the full article",
        "read the full story",
        "read the rest",
        "read the rest of this entry",
        "read the rest of this entry »",
        "read more",
        "read more...",
        "read more…",
        "read more »",
        "continue reading",
        "continue reading...",
        "continue reading…",
        "continue reading »",
        "view original",
        "view full article",
        "view on website",
        "view article",
        "see full article",
        "see more",
        "comments",
        "view comments",
        "view all comments",
        "leave a comment",
        "0 comments",
        "discuss on hacker news"
    ]

    /// Strips trailing paragraphs whose entire content is a single Markdown
    /// link with text matching `trailingFeedCTATexts`. Targets boilerplate
    /// like Ars Technica's "Read full article" / "Comments" footer that
    /// shows up in partial-feed RSS items.
    static func removeTrailingFeedCTAParagraphs(_ paragraphs: [String]) -> [String] {
        var result = paragraphs
        while let last = result.last, isFeedCTAParagraph(last) {
            result.removeLast()
        }
        return result
    }

    /// Detects whether feed-supplied HTML carries a "Read full article" /
    /// "Comments" style anchor near its end, indicating the snippet is a
    /// partial preview rather than the full article body. Used by the
    /// automatic extraction cascade to skip the feed-content fallback and
    /// fetch the canonical URL instead.
    static func looksLikePartialFeedSnippet(_ html: String) -> Bool {
        let tail = String(html.suffix(4000))
        guard let regex = anchorTagRegex else { return false }
        let nsTail = tail as NSString
        let matches = regex.matches(
            in: tail, range: NSRange(location: 0, length: nsTail.length)
        )
        for match in matches {
            let inner = nsTail.substring(with: match.range(at: 1))
                .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                .replacingOccurrences(of: "&nbsp;", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            if trailingFeedCTATexts.contains(inner) {
                return true
            }
        }
        return false
    }

    private static func isFeedCTAParagraph(_ paragraph: String) -> Bool {
        let trimmed = paragraph.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        guard trimmed.hasPrefix("["), let regex = singleMarkdownLinkRegex else { return false }
        let nsTrimmed = trimmed as NSString
        guard let match = regex.firstMatch(
            in: trimmed,
            range: NSRange(location: 0, length: nsTrimmed.length)
        ), match.numberOfRanges >= 2 else {
            return false
        }
        let linkText = nsTrimmed.substring(with: match.range(at: 1))
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return trailingFeedCTATexts.contains(linkText)
    }

    /// Strips tags from *raw* HTML that bypassed the DOM parser, then decodes
    /// entities. Only ever run before decoding: SwiftSoup's `text()` output is
    /// already decoded, so stripping there would delete legitimately encoded
    /// angle brackets such as `&lt;strong&gt;`.
    static func stripRemainingHTMLTags(_ html: String) -> String {
        let result = html.replacingOccurrences(
            of: #"</?[A-Za-z][A-Za-z0-9:-]*(?:\s[^<>]*)?/?>"#,
            with: "",
            options: .regularExpression
        )
        return normalizeExtractedText(decodeHTMLEntities(result))
    }

    /// `&amp;` is decoded last so double-encoded text such as `&amp;lt;`
    /// resolves to `&lt;` instead of collapsing all the way to `<`.
    static func decodeHTMLEntities(_ text: String) -> String {
        var result = text
        result = result.replacingOccurrences(of: "&lt;", with: "<")
        result = result.replacingOccurrences(of: "&gt;", with: ">")
        result = result.replacingOccurrences(of: "&quot;", with: "\"")
        result = result.replacingOccurrences(of: "&#39;", with: "'")
        result = result.replacingOccurrences(of: "&apos;", with: "'")
        result = result.replacingOccurrences(of: "&nbsp;", with: " ")
        result = result.replacingOccurrences(of: "&amp;", with: "&")
        return result
    }

    static func normalizeExtractedText(_ text: String) -> String {
        mapOutsideCodeSpans(in: text) { segment in
            collapseSpacesAndExcessNewlines(in: segment)
        }.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func collapseSpacesAndExcessNewlines(in text: String) -> String {
        var result = ""
        result.reserveCapacity(text.utf8.count)
        var inHorizontalSpace = false
        var newlineCount = 0

        for character in text {
            if character == " " || character == "\t" {
                newlineCount = 0
                if !inHorizontalSpace {
                    result.append(" ")
                    inHorizontalSpace = true
                }
            } else if character == "\n" {
                inHorizontalSpace = false
                newlineCount += 1
                if newlineCount <= 2 {
                    result.append("\n")
                }
            } else {
                inHorizontalSpace = false
                newlineCount = 0
                result.append(character)
            }
        }
        return result
    }

    private static func collapseExcessNewlines(in text: String) -> String {
        guard text.contains("\n\n\n") else { return text }
        var result = ""
        result.reserveCapacity(text.utf8.count)
        var newlineCount = 0
        for character in text {
            if character == "\n" {
                newlineCount += 1
                if newlineCount <= 2 {
                    result.append("\n")
                }
            } else {
                newlineCount = 0
                result.append(character)
            }
        }
        return result
    }
}
