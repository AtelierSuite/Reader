import Foundation
import SwiftSoup

public nonisolated extension HTMLContentExtractor {

    // MARK: - Content Discovery

    private static let blockElementSet: Set<String> = Set(blockElements)
    private static let imageLikeTags: Set<String> = ["img", "amp-img", "picture"]
    private static let headingTags: Set<String> = ["h1", "h2", "h3", "h4", "h5", "h6"]
    private static let structuralTags: Set<String> = ["div", "section", "article", "main", "aside"]
    private static let specialTags: Set<String> = ["table", "pre", "dl", "details"]
    private static let codeBlockClasses = [
        "ch-codeblock", "highlight", "code-block",
        "codeblock", "prism-code", "shiki"
    ]

    /// Scores every selector match by its non-link paragraph text so a teaser
    /// `<article>` card can't beat the real body just by appearing first.
    /// Near-ties go to the more precise (earlier) selector.
    static func findMainContent(from doc: Document) throws -> Element {
        var candidates: [ContentCandidate] = []
        var seenElements: Set<ObjectIdentifier> = []
        for (selectorRank, selector) in contentSelectors.enumerated() {
            for element in try doc.select(selector).array().prefix(20) {
                let identifier = ObjectIdentifier(element)
                guard seenElements.insert(identifier).inserted else { continue }
                let score = proseScore(of: element)
                if score == 0, (try? element.text().count) ?? 0 <= 100 {
                    continue
                }
                candidates.append(ContentCandidate(
                    element: element, selectorRank: selectorRank, score: score
                ))
            }
        }
        guard let bestScore = candidates.map(\.score).max(), bestScore > 0 else {
            return candidates.first?.element ?? doc.body() ?? doc
        }
        let nearBest = candidates.filter { $0.score * 100 >= bestScore * 85 }
        return nearBest.min { $0.selectorRank < $1.selectorRank }?.element ?? doc.body() ?? doc
    }

    private struct ContentCandidate {
        let element: Element
        let selectorRank: Int
        let score: Int
    }

    private static func proseScore(of element: Element) -> Int {
        var score = 0
        accumulateProseScore(in: element, score: &score)
        return score
    }

    private static let maxDOMRecursionDepth = 256

    private static func accumulateProseScore(in container: Element, score: inout Int, depth: Int = 0) {
        guard depth < maxDOMRecursionDepth else { return }
        for child in container.children().array() {
            if child.tagName().lowercased() == "p" {
                let textLength = (try? child.text().count) ?? 0
                var linkLength = 0
                accumulateLinkLength(in: child, linkLength: &linkLength, depth: depth + 1)
                score += max(textLength - linkLength, 0)
            } else {
                accumulateProseScore(in: child, score: &score, depth: depth + 1)
            }
        }
    }

    private static func accumulateLinkLength(in container: Element, linkLength: inout Int, depth: Int = 0) {
        guard depth < maxDOMRecursionDepth else { return }
        for child in container.children().array() {
            if child.tagName().lowercased() == "a" {
                linkLength += (try? child.text().count) ?? 0
            } else {
                accumulateLinkLength(in: child, linkLength: &linkLength, depth: depth + 1)
            }
        }
    }

    // MARK: - Paragraph Extraction

    static func extractParagraphs(
        from element: Element,
        baseURL: URL? = nil,
        excludeTitle: String? = nil
    ) throws -> [String] {
        var paragraphs: [String] = []
        try collectBlocks(from: element, into: &paragraphs,
                          baseURL: baseURL, excludeTitle: excludeTitle)

        log("Extract", "collectBlocks produced \(paragraphs.count) blocks")
        for (index, block) in paragraphs.enumerated() {
            if block.hasPrefix("{{IMG}}") {
                log("Extract", "  [\(index)] image: \(block.prefix(120))")
            } else if block.hasPrefix("{{CODE}}") {
                log("Extract", "  [\(index)] code (\(block.count) chars)")
            } else {
                log("Extract", "  [\(index)] text (\(block.count) chars): \(block.prefix(80))")
            }
        }

        if paragraphs.isEmpty {
            let text = try textContent(of: element, baseURL: baseURL)
            if text.isEmpty { return [] }
            let split = text.components(separatedBy: "\n\n")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            return split.isEmpty ? [text] : split
        }

        return paragraphs
    }

    /// Extracts and resolves the best image URL from an `<img>`, `<amp-img>`, or `<picture>`.
    static func extractImageSrc(
        from element: Element, tag: String, baseURL: URL?
    ) -> String? {
        let imgElement: Element?
        if imageLikeTags.contains(tag) {
            imgElement = element
        } else {
            imgElement = try? element.select("img, amp-img, picture").first()
        }
        guard let imgElement,
              let src = bestImageURL(from: imgElement), !src.isEmpty else {
            return nil
        }
        guard isLikelyContentImage(src, element: imgElement) else {
            log("Image", "Skipped non-content <\(tag)>: \(src)")
            return nil
        }
        guard let resolved = resolveURL(src, against: baseURL) else {
            return nil
        }
        log("Image", "Extracted <\(tag)>: \(resolved)")
        return resolved
    }

    /// Walks the DOM collecting text from block-level elements and leaf wrappers.
    static func collectBlocks(
        from element: Element,
        into paragraphs: inout [String],
        baseURL: URL? = nil,
        excludeTitle: String? = nil,
        depth: Int = 0
    ) throws {
        guard depth < maxDOMRecursionDepth else { return }
        for child in element.children() {
            try collectBlock(
                from: child,
                into: &paragraphs,
                baseURL: baseURL,
                excludeTitle: excludeTitle,
                depth: depth
            )
        }
    }

    private static func collectBlock(
        from child: Element,
        into paragraphs: inout [String],
        baseURL: URL?,
        excludeTitle: String?,
        depth: Int
    ) throws {
        guard depth < maxDOMRecursionDepth else { return }
        let tag = child.tagName().lowercased()
        if tag == "details", isSpoilerElement(child) {
            if let marker = try spoilerMarker(from: child, baseURL: baseURL, excludeTitle: excludeTitle, depth: depth) {
                paragraphs.append(marker)
            }
            return
        }
        if tag == "table" {
            if let marker = tableMarker(from: child, baseURL: baseURL) {
                paragraphs.append(marker)
            }
            return
        }
        if tag == "dl" {
            if let marker = definitionListMarker(from: child, baseURL: baseURL) {
                paragraphs.append(marker)
            }
            return
        }
        if let math = mathMarker(from: child) {
            paragraphs.append(math)
            return
        }
        if tag == "img" || tag == "picture" || tag == "amp-img" {
            collectImageBlock(from: child, tag: tag, baseURL: baseURL, into: &paragraphs)
            return
        }
        if tag == "figure" {
            try collectFigureBlock(from: child, baseURL: baseURL, into: &paragraphs)
            return
        }
        if tag == "a", collectAnchorImage(from: child, baseURL: baseURL, into: &paragraphs) {
            return
        }
        if tag == "pre" || isCodeBlockWrapper(child) {
            try collectCodeBlock(from: child, tag: tag, into: &paragraphs)
            return
        }
        if blockElementSet.contains(tag) || isLeafBlock(child) {
            try collectTextBlock(
                from: child, tag: tag, baseURL: baseURL,
                excludeTitle: excludeTitle, into: &paragraphs
            )
            return
        }
        log("Block", "<\(tag)> → wrapper, recursing into children")
        try collectBlocks(from: child, into: &paragraphs,
                          baseURL: baseURL, excludeTitle: excludeTitle, depth: depth + 1)
    }

    private static func collectImageBlock(
        from child: Element, tag: String, baseURL: URL?, into paragraphs: inout [String]
    ) {
        if let resolved = extractImageSrc(from: child, tag: tag, baseURL: baseURL) {
            log("Block", "<\(tag)> → image: \(resolved)")
            paragraphs.append("{{IMG}}\(resolved){{/IMG}}")
        } else {
            log("Block", "<\(tag)> → skipped (no valid src)")
        }
    }

    private static func collectFigureBlock(
        from child: Element, baseURL: URL?, into paragraphs: inout [String]
    ) throws {
        if let resolved = extractImageSrc(from: child, tag: "figure", baseURL: baseURL) {
            let linkHref = try? child.select("a[href]").first()?.attr("href")
            let suffix = linkSuffix(for: linkHref, baseURL: baseURL)
            log("Block", "<figure> → image: \(resolved)\(suffix.isEmpty ? "" : " (linked)")")
            paragraphs.append("{{IMG}}\(resolved)\(suffix){{/IMG}}")
        } else {
            log("Block", "<figure> → skipped (no valid image)")
        }
        if let caption = try? child.select("figcaption").first() {
            let captionText = try textContent(of: caption, baseURL: baseURL)
            if !captionText.isEmpty {
                log("Block", "<figcaption> → \(captionText.prefix(80))")
                paragraphs.append("*\(captionText)*")
            }
        }
    }

    private static func collectAnchorImage(
        from child: Element, baseURL: URL?, into paragraphs: inout [String]
    ) -> Bool {
        guard let imgChild = try? child.select("img, picture").first(),
              let resolved = extractImageSrc(
                from: imgChild,
                tag: imgChild.tagName().lowercased(),
                baseURL: baseURL
              ) else { return false }
        let linkHref = try? child.attr("href")
        let suffix = linkSuffix(for: linkHref, baseURL: baseURL)
        log("Block", "<a> → linked image: \(resolved)")
        paragraphs.append("{{IMG}}\(resolved)\(suffix){{/IMG}}")
        return true
    }

    private static func isSpoilerElement(_ element: Element) -> Bool {
        if element.hasAttr("data-spoiler") { return true }
        let className = (try? element.className()) ?? ""
        return className.split(whereSeparator: \.isWhitespace).contains("sakura-spoiler")
    }

    private static func spoilerMarker(
        from element: Element, baseURL: URL?, excludeTitle: String?, depth: Int
    ) throws -> String? {
        var label = ""
        var innerParagraphs: [String] = []
        for child in element.children().array() {
            if child.tagName().lowercased() == "summary" && label.isEmpty {
                label = (try? child.text().trimmingCharacters(in: .whitespacesAndNewlines)) ?? ""
            } else {
                try collectBlock(
                    from: child, into: &innerParagraphs,
                    baseURL: baseURL, excludeTitle: excludeTitle, depth: depth + 1
                )
            }
        }
        if innerParagraphs.isEmpty {
            let ownText = element.ownText().trimmingCharacters(in: .whitespacesAndNewlines)
            if !ownText.isEmpty {
                innerParagraphs.append(ArticleMarker.escape(ownText))
            }
        }
        let body = innerParagraphs.joined(separator: "\n\n")
        guard !label.isEmpty || !body.isEmpty else { return nil }
        let escapedLabel = ArticleMarker.escape(label)
        return "{{SPOILER}}\(escapedLabel)\n\(body){{/SPOILER}}"
    }

    private static func collectCodeBlock(
        from child: Element, tag: String, into paragraphs: inout [String]
    ) throws {
        let codeText = try codeContent(of: child)
        if !codeText.isEmpty {
            log("Block", "<\(tag)> → code block (\(codeText.count) chars)")
            paragraphs.append("{{CODE}}\(codeText){{/CODE}}")
        } else {
            log("Block", "<\(tag)> → empty code block, skipped")
        }
    }

    private static func collectTextBlock(
        from child: Element,
        tag: String,
        baseURL: URL?,
        excludeTitle: String?,
        into paragraphs: inout [String]
    ) throws {
        if tag == "p", child.children().isEmpty(),
           let rawText = try? child.text(),
           let marker = embedMarkerParagraph(rawText) {
            paragraphs.append(marker)
            return
        }
        var text = try textContent(of: child, baseURL: baseURL)
        guard !text.isEmpty else {
            log("Block", "<\(tag)> → empty text, skipped")
            return
        }
        if headingTags.contains(tag),
           let excludeTitle,
           text.markdownUnescaped.caseInsensitiveCompare(excludeTitle) == .orderedSame {
            log("Block", "<\(tag)> → skipped (matches article title)")
            return
        }
        switch tag {
        case "h1": text = "# \(text)"
        case "h2": text = "## \(text)"
        case "h3": text = "### \(text)"
        case "h4", "h5", "h6": text = "**\(text)**"
        default: break
        }
        let kind = isLeafBlock(child) && !blockElementSet.contains(tag) ? "leaf" : tag
        log("Block", "<\(kind)> → text (\(text.count) chars): \(text.prefix(80))")
        paragraphs.append(text)
    }

    /// Builds an `{{IMGLINK}}` suffix when an image is wrapped in a link.
    static func linkSuffix(for href: String?, baseURL: URL?) -> String {
        guard let href, !href.isEmpty,
              let resolved = resolveURL(href, against: baseURL) else {
            return ""
        }
        return "{{IMGLINK}}\(resolved){{/IMGLINK}}"
    }

    /// Detects non-`<pre>` code block containers like `.ch-codeblock` or `.highlight`.
    static func isCodeBlockWrapper(_ element: Element) -> Bool {
        let className = (try? element.className()) ?? ""
        guard !className.isEmpty else { return false }
        for classNameToken in codeBlockClasses where className.contains(classNameToken) {
            return true
        }
        return false
    }

    /// True when a wrapper has no block-level or structural children and should be a paragraph.
    /// `<table>` and `<pre>` always trigger non-leaf behavior so they are not flattened
    /// into their wrapper's text content.
    static func isLeafBlock(_ element: Element) -> Bool {
        for child in element.children() {
            let tag = child.tagName().lowercased()
            if blockElementSet.contains(tag)
                || structuralTags.contains(tag)
                || specialTags.contains(tag)
                || isCodeBlockWrapper(child) {
                return false
            }
        }
        return element.hasText()
    }
}
