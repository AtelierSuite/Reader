import Foundation
import SwiftSoup

public nonisolated extension HTMLContentExtractor {

    private static let maxAdditionalPages = 4

    /// Follows "next page" links and returns concatenated extracted text.
    /// Respects `ArticleParser.followPagination` in UserDefaults.
    static func fetchPaginatedExtras(
        from html: String,
        baseURL: URL,
        excludeTitle: String? = nil
    ) async -> String? {
        guard shouldFollowPagination() else { return nil }
        let urls = nextPageURLs(from: html, baseURL: baseURL)
        return await fetchPaginatedExtras(urls: urls, baseURL: baseURL, excludeTitle: excludeTitle)
    }

    static func fetchPaginatedExtras(
        urls: [URL],
        baseURL: URL,
        excludeTitle: String? = nil
    ) async -> String? {
        guard shouldFollowPagination(), !urls.isEmpty else { return nil }

        var uniqueURLs: [URL] = []
        var visited: Set<String> = [baseURL.absoluteString]
        for nextURL in urls.prefix(maxAdditionalPages) {
            if visited.insert(nextURL.absoluteString).inserted {
                uniqueURLs.append(nextURL)
            }
        }
        guard !uniqueURLs.isEmpty else { return nil }

        var orderedPages: [Int: String] = [:]
        await withTaskGroup(of: (Int, String?).self) { group in
            for (index, nextURL) in uniqueURLs.enumerated() {
                group.addTask {
                    do {
                        let (data, response) = try await URLSession.shared.pageData(
                            for: URLRequest.sakura(url: nextURL)
                        )
                        guard let pageHTML = HTMLDataDecoder.decode(data, response: response) else {
                            return (index, nil)
                        }
                        let text = extractText(
                            fromHTML: pageHTML,
                            baseURL: nextURL,
                            excludeTitle: excludeTitle
                        )
                        return (index, text)
                    } catch {
                        return (index, nil)
                    }
                }
            }
            for await (index, text) in group {
                if let text, !text.isEmpty {
                    orderedPages[index] = text
                }
            }
        }

        let combined = uniqueURLs.indices.compactMap { orderedPages[$0] }
        return combined.isEmpty ? nil : combined.joined(separator: "\n\n")
    }

    private static func shouldFollowPagination() -> Bool {
        let defaults = UserDefaults.standard
        let key = "ArticleParser.followPagination"
        if defaults.object(forKey: key) != nil, !defaults.bool(forKey: key) {
            return false
        }
        return true
    }

    /// Returns unique next-page URLs from rel=next and common "Next" anchors.
    static func nextPageURLs(from html: String, baseURL: URL) -> [URL] {
        guard let doc = try? SwiftSoup.parse(html, baseURL.absoluteString) else {
            return []
        }
        return nextPageURLs(from: doc, baseURL: baseURL)
    }

    private static let nextPageClasses: Set<String> = [
        "next", "next-page", "pagination-next", "pagenextload"
    ]

    private static let nextPageAriaLabels: Set<String> = [
        "next", "next page"
    ]

    private static let nextPageLabels: Set<String> = [
        "next", "next >", "next ›", "next page", "›"
    ]

    static func nextPageURLs(from document: Document, baseURL: URL) -> [URL] {
        var collector = NextPageURLCollector(baseURL: baseURL)

        if let head = document.head() {
            for child in head.children().array() where child.tagName().lowercased() == "link" {
                let rel = ((try? child.attr("rel")) ?? "").lowercased()
                if rel == "next", let href = try? child.attr("href"), !href.isEmpty {
                    collector.add(href)
                }
            }
        }

        if let body = document.body() {
            var inspectedAnchors = 0
            collectNextPageAnchors(
                in: body,
                inspectedAnchors: &inspectedAnchors,
                into: &collector
            )
        }
        return collector.urls
    }

    private static func collectNextPageAnchors(
        in container: Element,
        depth: Int = 0,
        inspectedAnchors: inout Int,
        into collector: inout NextPageURLCollector
    ) {
        guard depth < maxTraversalDepth else { return }
        for child in container.children().array() {
            if child.tagName().lowercased() == "a" {
                let href = (try? child.attr("href")) ?? ""
                if !href.isEmpty {
                    let rel = ((try? child.attr("rel")) ?? "").lowercased()
                    if rel == "next" {
                        collector.add(href)
                    } else if hasNextPageClassOrAriaLabel(child) {
                        collector.add(href)
                    } else if inspectedAnchors < 300 {
                        inspectedAnchors += 1
                        let text = ((try? child.text()) ?? "")
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                            .lowercased()
                        if nextPageLabels.contains(text) {
                            collector.add(href)
                        }
                    }
                }
            }
            collectNextPageAnchors(
                in: child,
                depth: depth + 1,
                inspectedAnchors: &inspectedAnchors,
                into: &collector
            )
        }
    }

    private static func hasNextPageClassOrAriaLabel(_ anchor: Element) -> Bool {
        if let classAttribute = try? anchor.attr("class"), !classAttribute.isEmpty {
            for token in classAttribute.split(whereSeparator: \.isWhitespace) {
                if nextPageClasses.contains(token.lowercased()) {
                    return true
                }
            }
        }
        if let ariaLabel = try? anchor.attr("aria-label"), !ariaLabel.isEmpty {
            if nextPageAriaLabels.contains(ariaLabel.lowercased()) {
                return true
            }
        }
        return false
    }
}
