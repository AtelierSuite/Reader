import Foundation
import SwiftSoup

public nonisolated struct SubstackExtractor: SiteContentExtractor {

    public func canHandle(url: URL) -> Bool {
        matchesHost(url, ["substack.com"]) && url.path.hasPrefix("/p/")
    }

    public func prefersFeedContent(for _: URL) -> Bool { true }

    public func extract(
        document: Document,
        baseURL: URL,
        excludeTitle: String?
    ) -> ExtractionResult? {
        guard let body = try? document.select(".available-content .body.markup").first(),
              let html = try? body.outerHtml(), !html.isEmpty else {
            return nil
        }
        let text = HTMLContentExtractor.extractText(
            fromHTML: html,
            baseURL: baseURL,
            excludeTitle: excludeTitle
        )
        let metadata = HTMLContentExtractor.extractMetadata(from: document)
        return ExtractionResult(text: text, metadata: metadata)
    }
}
