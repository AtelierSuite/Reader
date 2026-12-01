import Foundation
import SwiftSoup

public nonisolated struct SlashdotExtractor: SiteContentExtractor {

    public var prefersDesktopUserAgent: Bool { true }

    public func canHandle(url: URL) -> Bool {
        matchesHost(url, ["slashdot.org"])
    }

    public func extract(
        document: Document,
        baseURL: URL,
        excludeTitle: String?
    ) -> ExtractionResult? {
        guard let body = try? document.select("article.fhitem-story .body > div[id^=text-]").first(),
              let html = paragraphedHTML(of: body, in: document) else {
            return nil
        }

        let text = HTMLContentExtractor.extractText(
            fromHTML: html,
            baseURL: baseURL,
            excludeTitle: excludeTitle
        )
        var metadata = HTMLContentExtractor.extractMetadata(from: document)
        if metadata.leadImageURL?.contains("/sd/topics/") == true {
            metadata.leadImageURL = nil
        }
        if metadata.author == nil,
           let author = try? document.select("article.fhitem-story .story-byline a").first()?.text(),
           !author.isEmpty {
            metadata.author = author
        }
        return ExtractionResult(text: text, metadata: metadata)
    }

    /// Stories are bare text split by `<br>` tags and blank lines, with multi-paragraph quotes wrapped in `<i>`.
    private func paragraphedHTML(of body: Element, in document: Document) -> String? {
        document.outputSettings().prettyPrint(pretty: false)
        defer { document.outputSettings().prettyPrint(pretty: true) }
        guard let innerHTML = try? body.html() else { return nil }
        let rawParagraphs = innerHTML
            .replacing(#/</i>\s*<br\s*/?>/#, with: "</i>\n\n")
            .split(separator: #/<br\s*/?>(?:\s*<br\s*/?>)+|\r?\n[ \t]*\r?\n|\r?\n[ \t]*(?=<i\b)/#)
            .map { chunk in
                chunk
                    .replacing(#/(?:\s*<br\s*/?>)+\s*$/#, with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            .filter { !$0.isEmpty }
        guard !rawParagraphs.isEmpty else { return nil }

        var isInsideItalic = false
        let balancedParagraphs = rawParagraphs.map { chunk -> String in
            var paragraph = chunk
            let openCount = chunk.matches(of: #/<i\b[^>]*>/#).count
            let closeCount = chunk.matches(of: #/</i>/#).count
            if isInsideItalic, paragraph.firstMatch(of: #/^\s*<i\b/#) == nil {
                paragraph = "<i>" + paragraph
            }
            if openCount > closeCount {
                isInsideItalic = true
            } else if closeCount > openCount {
                isInsideItalic = false
            }
            if isInsideItalic {
                paragraph += "</i>"
            }
            return "<p>\(paragraph)</p>"
        }
        return "<div>" + balancedParagraphs.joined() + "</div>"
    }
}
