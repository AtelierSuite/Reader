import Foundation
import SwiftSoup

public nonisolated struct CleanedNewsletterHTML: Sendable {
    public let html: String
    public let viewInBrowserURL: String?
    public let leadImageURL: String?
    public let summary: String?
}

/// Cleans table-based newsletter HTML for comfortable reading: extracts "view in browser" links,
/// strips hidden preheaders, tracking pixels, remote images (by default), footers/unsubscribe blocks,
/// unwraps presentational tables, and optionally unwraps tracking redirect URLs.
public nonisolated enum NewsletterHTMLCleaner {

    private static let viewInBrowserPhrases: [String] = [
        "view in browser", "view this email in your browser", "view online", "read online",
        "read in browser", "open in browser", "web version", "view as a web page",
        "view web version", "read this online", "see it in your browser",
        "ブラウザで表示", "ブラウザで見る", "webで表示", "webで見る", "ウェブで見る", "オンラインで読む"
    ]

    private static let unsubscribePhrases: [String] = [
        "unsubscribe", "manage your preferences", "manage preferences", "email preferences",
        "update your preferences", "opt out", "opt-out", "change your subscription",
        "you received this email because", "you are receiving this email because",
        "you're receiving this because", "sent to ", "powered by substack", "powered by beehiiv",
        "powered by convertkit", "powered by mailchimp",
        "配信停止", "配信解除", "購読解除", "メール配信の停止", "メルマガ解除", "配信設定の変更"
    ]

    private static let trackingQueryParameters: Set<String> = [
        "utm_source", "utm_medium", "utm_campaign", "utm_term", "utm_content", "utm_id",
        "mc_cid", "mc_eid", "fbclid", "gclid", "dclid", "msclkid", "yclid",
        "mkt_tok", "trk", "trkcampaign", "ref_src", "_hsenc", "_hsmi", "vero_id",
        "oliid", "oly_anon_id", "oly_enc_id", "rb_clickid", "s_cid", "sc_lid", "sc_uid"
    ]

    private static let redirectQueryKeys: [String] = [
        "url", "u", "target", "dest", "destination", "redirect", "redirect_url", "r", "link", "to"
    ]

    private static let trackingPixelHostFragments: [String] = [
        "open.substack.com", "track.", "pixel.", "beacon.", "mailtrack.", "click.convertkit-mail",
        "mandrillapp.com/track/open", "list-manage.com/track/open", "sendgrid.net/wf/open",
        "email.mg.", "analytics.", "doubleclick.net", "google-analytics.com"
    ]

    public static func clean(
        html: String,
        loadsRemoteImages: Bool,
        unwrapsTrackingLinks: Bool
    ) -> CleanedNewsletterHTML {
        guard let document = try? SwiftSoup.parse(html),
              let body = document.body() else {
            return CleanedNewsletterHTML(html: html, viewInBrowserURL: nil, leadImageURL: nil, summary: nil)
        }

        let viewInBrowserURL = extractViewInBrowserURL(in: body, unwrapsTrackingLinks: unwrapsTrackingLinks)

        removeHiddenPreheaders(in: body)
        removeNonContentElements(in: body)
        removeFooterAndUnsubscribeBlocks(in: body)
        let leadImageURL = processImages(in: body, loadsRemoteImages: loadsRemoteImages)
        if unwrapsTrackingLinks {
            unwrapTrackingLinks(in: body)
        }
        unwrapLayoutTables(in: body)
        pruneEmptyContainers(in: body)
        numberOrderedLists(in: body)

        let cleanedHTML = ((try? body.html()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let baseURL = viewInBrowserURL.flatMap(URL.init(string:))
        let summary = FeedDialectText.summary(fromHTML: cleanedHTML, baseURL: baseURL)

        return CleanedNewsletterHTML(
            html: cleanedHTML,
            viewInBrowserURL: viewInBrowserURL,
            leadImageURL: leadImageURL,
            summary: summary
        )
    }

    // MARK: - View in Browser

    static func extractViewInBrowserURL(in body: Element, unwrapsTrackingLinks: Bool) -> String? {
        guard let anchors = try? body.select("a[href]") else { return nil }
        for anchor in anchors {
            let text = ((try? anchor.text()) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            let title = ((try? anchor.attr("title")) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            guard !text.isEmpty || !title.isEmpty else { continue }
            let combined = "\(text) \(title)"
            guard viewInBrowserPhrases.contains(where: { combined.contains($0) }) else { continue }
            let rawHref = ((try? anchor.attr("href")) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard rawHref.hasPrefix("http://") || rawHref.hasPrefix("https://") else { continue }
            let resolved = unwrapsTrackingLinks ? unwrapTrackingURL(rawHref) : rawHref
            if !resolved.lowercased().contains("unsubscribe") {
                return resolved
            }
        }
        return nil
    }

    // MARK: - Preheader & Non-Content Removal

    private static func removeHiddenPreheaders(in body: Element) {
        guard let elements = try? body.select("[style], .preheader, .preview-text, [class*=preheader], [class*=preview-text]") else {
            return
        }
        for element in elements.array().reversed() where element.parent() != nil {
            let className = ((try? element.className()) ?? "").lowercased()
            let style = InlineStyle(of: element)
            let isHidden = style.isHidden
                || (style.hasZeroFontSize && !restoresVisibleContent(in: element))
                || className.contains("preheader")
                || className.contains("preview-text")
            if isHidden {
                _ = try? element.remove()
            }
        }
    }

    /// Email builders put `font-size:0` on section wrappers to close gaps, then set a real size inside.
    private static func restoresVisibleContent(in element: Element) -> Bool {
        guard let descendants = try? element.select("img, [style]") else { return false }
        return descendants.array().contains { descendant in
            guard descendant !== element else { return false }
            if descendant.tagName().lowercased() == "img" {
                return !isTrackingPixel(descendant, source: (try? descendant.attr("src")) ?? "")
            }
            return InlineStyle(of: descendant).hasVisibleFontSize
        }
    }

    private static func removeNonContentElements(in body: Element) {
        if let nodes = try? body.select("style, script, noscript, meta, link, title, head") {
            for node in nodes.array() where node.parent() != nil {
                _ = try? node.remove()
            }
        }
        removeComments(in: body)
    }

    private static func removeComments(in node: Node) {
        for child in node.getChildNodes() {
            if child is Comment {
                try? child.remove()
            } else {
                removeComments(in: child)
            }
        }
    }

    // MARK: - Footer & Unsubscribe Stripping

    private static func removeFooterAndUnsubscribeBlocks(in body: Element) {
        if let semanticFooters = try? body.select("footer, [class*=footer], [id*=footer], [class*=unsubscribe], [id*=unsubscribe]") {
            for element in semanticFooters.array().reversed() where element.parent() != nil {
                let text = ((try? element.text()) ?? "").lowercased()
                if text.count < 1200 && unsubscribePhrases.contains(where: { text.contains($0) }) {
                    _ = try? element.remove()
                }
            }
        }

        if let candidates = try? body.select("p, div, td, tr") {
            for element in candidates.array().reversed() where element.parent() != nil {
                let text = ((try? element.text()) ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()
                guard !text.isEmpty, text.count < 360 else { continue }
                let hasUnsubscribe = unsubscribePhrases.contains(where: { text.contains($0) })
                let isShortViewInBrowserOnly = text.count < 80
                    && viewInBrowserPhrases.contains(where: { text.contains($0) })
                if hasUnsubscribe || isShortViewInBrowserOnly {
                    _ = try? element.remove()
                }
            }
        }
    }

    // MARK: - Remote Image & Tracking Pixel Blocking

    private static func processImages(in body: Element, loadsRemoteImages: Bool) -> String? {
        guard let images = try? body.select("img") else { return nil }
        var leadImageURL: String?
        for image in images.array() where image.parent() != nil {
            let source = ((try? image.attr("src")) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if isTrackingPixel(image, source: source) {
                _ = try? image.remove()
                continue
            }
            let isRemote = source.hasPrefix("http://") || source.hasPrefix("https://")
            if isRemote && !loadsRemoteImages {
                _ = try? image.remove()
                continue
            }
            if leadImageURL == nil && isRemote && !isSmallIconImage(image) {
                leadImageURL = source
            }
        }
        return leadImageURL
    }

    static func isTrackingPixel(_ image: Element, source: String) -> Bool {
        let loweredSource = source.lowercased()
        if trackingPixelHostFragments.contains(where: { loweredSource.contains($0) }) {
            return true
        }
        let width = parseDimension((try? image.attr("width")) ?? "")
        let height = parseDimension((try? image.attr("height")) ?? "")
        if let width, width <= 2 { return true }
        if let height, height <= 2 { return true }
        let style = InlineStyle(of: image)
        return style.isHidden || style.isPixelSized
    }

    private static func isSmallIconImage(_ image: Element) -> Bool {
        if let width = parseDimension((try? image.attr("width")) ?? ""), width < 64 { return true }
        if let height = parseDimension((try? image.attr("height")) ?? ""), height < 64 { return true }
        return false
    }

    private static func parseDimension(_ raw: String) -> Double? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "px", with: "")
        guard !trimmed.isEmpty else { return nil }
        return Double(trimmed)
    }

    // MARK: - Layout Table Unwrapping

    private static func unwrapLayoutTables(in body: Element) {
        for _ in 0..<8 {
            guard let tables = try? body.select("table"), !tables.isEmpty() else { break }
            var didUnwrapAny = false
            for table in tables.array().reversed() where table.parent() != nil {
                guard isLayoutTable(table) else { continue }
                var replacementChunks: [String] = []
                for row in directRows(of: table) {
                    for cell in row.children().array() {
                        let tag = cell.tagName().lowercased()
                        guard tag == "td" || tag == "th" else { continue }
                        let cellHTML = ((try? cell.html()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        if !cellHTML.isEmpty {
                            replacementChunks.append("<div>\(cellHTML)</div>")
                        }
                    }
                }
                let replacement = replacementChunks.joined()
                _ = try? table.before(replacement)
                _ = try? table.remove()
                didUnwrapAny = true
            }
            if !didUnwrapAny { break }
        }
    }

    private static func directRows(of table: Element) -> [Element] {
        var rows: [Element] = []
        for child in table.children().array() {
            let tag = child.tagName().lowercased()
            if tag == "tr" {
                rows.append(child)
            } else if tag == "tbody" || tag == "thead" || tag == "tfoot" {
                for row in child.children().array() where row.tagName().lowercased() == "tr" {
                    rows.append(row)
                }
            }
        }
        return rows
    }

    private static func isLayoutTable(_ table: Element) -> Bool {
        let role = ((try? table.attr("role")) ?? "").lowercased()
        if role == "presentation" || role == "none" { return true }
        let rows = directRows(of: table)
        let hasHeaders = table.children().array().contains { $0.tagName().lowercased() == "thead" }
            || rows.contains { row in row.children().array().contains { $0.tagName().lowercased() == "th" } }
        if hasHeaders { return false }
        let maxColumns = rows.map { row in
            row.children().array().filter {
                let tag = $0.tagName().lowercased()
                return tag == "td" || tag == "th"
            }.count
        }.max() ?? 0
        if maxColumns <= 1 { return true }
        let containsBlockContent = (try? table.select("p, h1, h2, h3, h4, blockquote, table, ul, ol").isEmpty()) == false
        return containsBlockContent
    }

    private static func pruneEmptyContainers(in body: Element) {
        if let containers = try? body.select("div, p, span, td, tr") {
            for container in containers.array().reversed() where container.parent() != nil {
                let text = ((try? container.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let hasMedia = (try? container.select("img, video, audio, hr").isEmpty()) == false
                if text.isEmpty && !hasMedia {
                    _ = try? container.remove()
                }
            }
        }
    }

    private static func numberOrderedLists(in body: Element) {
        guard let lists = try? body.select("ol") else { return }
        for list in lists.array() {
            let start = Int((try? list.attr("start")) ?? "") ?? 1
            let items = list.children().array().filter { $0.tagName().lowercased() == "li" }
            for (index, item) in items.enumerated() {
                let firstChild = item.children().first()
                let opensWithParagraph = firstChild?.tagName().lowercased() == "p" && item.ownText().isEmpty
                let target = opensWithParagraph ? firstChild ?? item : item
                _ = try? target.prependText("\(start + index). ")
            }
        }
    }

    // MARK: - Tracking Link Unwrapping

    private static func unwrapTrackingLinks(in body: Element) {
        guard let anchors = try? body.select("a[href]") else { return }
        for anchor in anchors {
            let rawHref = ((try? anchor.attr("href")) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard rawHref.hasPrefix("http://") || rawHref.hasPrefix("https://") else { continue }
            let unwrapped = unwrapTrackingURL(rawHref)
            if unwrapped != rawHref {
                _ = try? anchor.attr("href", unwrapped)
            }
        }
    }

    public static func unwrapTrackingURL(_ rawURL: String) -> String {
        guard let url = URL(string: rawURL),
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return rawURL
        }

        // Unwrap nested redirect query parameters when present.
        if let queryItems = components.queryItems {
            for key in redirectQueryKeys {
                if let value = queryItems.first(where: { $0.name.lowercased() == key })?.value,
                   let decoded = decodeCandidateURL(value) {
                    return stripTrackingParameters(from: decoded)
                }
            }
        }

        return stripTrackingParameters(from: rawURL)
    }

    private static func decodeCandidateURL(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            return trimmed
        }
        if let percentDecoded = trimmed.removingPercentEncoding,
           percentDecoded.hasPrefix("http://") || percentDecoded.hasPrefix("https://") {
            return percentDecoded
        }
        return nil
    }

    private static func stripTrackingParameters(from rawURL: String) -> String {
        guard var components = URLComponents(string: rawURL),
              let items = components.queryItems, !items.isEmpty else {
            return rawURL
        }
        let filtered = items.filter { item in
            !trackingQueryParameters.contains(item.name.lowercased())
        }
        components.queryItems = filtered.isEmpty ? nil : filtered
        return components.url?.absoluteString ?? rawURL
    }
}
