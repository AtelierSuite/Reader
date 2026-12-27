import Foundation
import SwiftSoup

nonisolated extension HTMLContentExtractor {

    static func extractTextByWalkingDOM(
        from element: Element,
        baseURL: URL?
    ) -> (text: String, hasPlaceholders: Bool) {
        let hasTextInContainer = !((try? element.text()) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .isEmpty
        var walker = DOMTextWalker(baseURL: baseURL, hasSurroundingText: hasTextInContainer)
        walker.walkChildren(of: element)
        return (walker.output, walker.hasPlaceholders)
    }

    private struct DOMTextWalker {
        private static let maxDepth = 256
        private static let inlineEmojiClasses: Set<String> = [
            "emoji", "custom_emoji", "custom-emoji", "emojione", "twemoji", "g-emoji", "wp-smiley"
        ]
        private static let maxInlineImagePixels: Double = 48

        let baseURL: URL?
        let hasSurroundingText: Bool
        var output = ""
        var hasPlaceholders = false
        private var lastWasSpace = true
        private var consecutiveBreaks = 0

        init(baseURL: URL?, hasSurroundingText: Bool = false) {
            self.baseURL = baseURL
            self.hasSurroundingText = hasSurroundingText
        }

        mutating func walkChildren(of element: Element, depth: Int = 0) {
            guard depth < Self.maxDepth else { return }
            for node in element.getChildNodes() {
                walkNode(node, depth: depth)
            }
        }

        private mutating func walkNode(_ node: Node, depth: Int) {
            if let textNode = node as? TextNode {
                let raw = textNode.getWholeText()
                let paragraph = (textNode.parent() as? Element)?.tagName() == "p"
                appendNormalizedText(paragraph ? raw.replacingOccurrences(of: "\n", with: " ") : raw)
                return
            }
            guard let childElement = node as? Element else { return }
            let tagName = childElement.tagName().lowercased()

            switch tagName {
            case "svg":
                return
            case "br":
                consecutiveBreaks += 1
                if consecutiveBreaks == 1 {
                    output.append("\n")
                } else if consecutiveBreaks == 2 {
                    output.append("\n")
                }
                lastWasSpace = false
            case "img", "amp-img", "picture":
                consecutiveBreaks = 0
                appendImage(from: childElement)
            case "a":
                consecutiveBreaks = 0
                appendAnchor(childElement, depth: depth + 1)
            case "strong", "b":
                consecutiveBreaks = 0
                appendWrapped(
                    childElement,
                    open: HTMLContentExtractor.boldOpenPlaceholder,
                    close: HTMLContentExtractor.boldClosePlaceholder,
                    depth: depth + 1
                )
            case "em", "i":
                consecutiveBreaks = 0
                appendWrapped(
                    childElement,
                    open: HTMLContentExtractor.italicOpenPlaceholder,
                    close: HTMLContentExtractor.italicClosePlaceholder,
                    depth: depth + 1
                )
            case "sup":
                consecutiveBreaks = 0
                appendWrapped(
                    childElement,
                    open: HTMLContentExtractor.supOpenPlaceholder,
                    close: HTMLContentExtractor.supClosePlaceholder,
                    depth: depth + 1
                )
            case "sub":
                consecutiveBreaks = 0
                appendWrapped(
                    childElement,
                    open: HTMLContentExtractor.subOpenPlaceholder,
                    close: HTMLContentExtractor.subClosePlaceholder,
                    depth: depth + 1
                )
            case "code":
                consecutiveBreaks = 0
                appendWrapped(
                    childElement,
                    open: HTMLContentExtractor.codeOpenPlaceholder,
                    close: HTMLContentExtractor.codeClosePlaceholder,
                    depth: depth + 1
                )
            case "ruby":
                consecutiveBreaks = 0
                appendRuby(childElement)
            default:
                walkChildren(of: childElement, depth: depth + 1)
            }
        }

        private mutating func appendWrapped(_ element: Element, open: String, close: String, depth: Int) {
            guard depth < Self.maxDepth else { return }
            hasPlaceholders = true
            output.append(open)
            walkChildren(of: element, depth: depth)
            output.append(close)
        }

        private mutating func appendImage(from element: Element) {
            guard let rawSource = HTMLContentExtractor.bestImageURL(from: element),
                  !rawSource.isEmpty,
                  let resolved = HTMLContentExtractor.resolveURL(rawSource, against: baseURL) else {
                return
            }
            if Self.isInlineImage(element, hasSurroundingText: hasSurroundingText) {
                let altText = ((try? element.attr("alt")) ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .replacingOccurrences(of: "|", with: "")
                hasPlaceholders = true
                output.append(HTMLContentExtractor.inlineImgOpenPlaceholder)
                output.append(resolved)
                if !altText.isEmpty {
                    output.append("|")
                    output.append(ArticleMarker.escape(altText))
                }
                output.append(HTMLContentExtractor.inlineImgClosePlaceholder)
                lastWasSpace = false
                return
            }
            guard HTMLContentExtractor.isLikelyContentImage(rawSource, element: element) else { return }
            hasPlaceholders = true
            output.append(HTMLContentExtractor.imgOpenPlaceholder)
            output.append(resolved)
            output.append(HTMLContentExtractor.imgClosePlaceholder)
            lastWasSpace = false
        }

        private static func isInlineImage(_ element: Element, hasSurroundingText: Bool) -> Bool {
            let classTokens = ((try? element.className()) ?? "")
                .lowercased()
                .split(whereSeparator: \.isWhitespace)
                .map(String.init)
            if classTokens.contains(where: { inlineEmojiClasses.contains($0) }) {
                return true
            }
            guard hasSurroundingText else { return false }
            let widthAttr = ((try? element.attr("width")) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let heightAttr = ((try? element.attr("height")) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let widthValue = parsePixelDimension(widthAttr)
            let heightValue = parsePixelDimension(heightAttr)
            if let widthValue, let heightValue, widthValue <= 2 && heightValue <= 2 {
                return false
            }
            if let widthValue, widthValue > 2, widthValue <= maxInlineImagePixels {
                return true
            }
            if let heightValue, heightValue > 2, heightValue <= maxInlineImagePixels {
                return true
            }
            return false
        }

        private static func parsePixelDimension(_ rawValue: String) -> Double? {
            guard !rawValue.isEmpty else { return nil }
            let trimmed = rawValue.lowercased().replacingOccurrences(of: "px", with: "")
            return Double(trimmed)
        }

        private mutating func appendAnchor(_ anchor: Element, depth: Int) {
            let children = anchor.children()
            if children.size() == 1, anchor.ownText().isEmpty, let onlyChild = children.first() {
                let childTag = onlyChild.tagName().lowercased()
                if childTag == "img" || childTag == "amp-img" || childTag == "picture" {
                    guard let rawSource = HTMLContentExtractor.bestImageURL(from: onlyChild),
                          !rawSource.isEmpty,
                          HTMLContentExtractor.isLikelyContentImage(rawSource, element: onlyChild),
                          let resolvedImage = HTMLContentExtractor.resolveURL(rawSource, against: baseURL) else {
                        return
                    }
                    hasPlaceholders = true
                    output.append(HTMLContentExtractor.imgOpenPlaceholder)
                    output.append(resolvedImage)
                    if let href = try? anchor.attr("href"),
                       !href.isEmpty,
                       let resolvedHref = HTMLContentExtractor.resolveURL(href, against: baseURL) {
                        output.append(HTMLContentExtractor.imgLinkOpenPlaceholder)
                        output.append(resolvedHref)
                        output.append(HTMLContentExtractor.imgLinkClosePlaceholder)
                    }
                    output.append(HTMLContentExtractor.imgClosePlaceholder)
                    lastWasSpace = false
                    return
                }
            }

            let href = (try? anchor.attr("href")) ?? ""
            guard !href.isEmpty else {
                walkChildren(of: anchor, depth: depth)
                return
            }

            var innerWalker = DOMTextWalker(baseURL: baseURL)
            innerWalker.lastWasSpace = false
            innerWalker.walkChildren(of: anchor, depth: depth)

            let visibleText = ((try? anchor.text()) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if visibleText.isEmpty || visibleText == href {
                return
            }

            let collapsedInner = innerWalker.output
                .replacingOccurrences(of: "\n\n", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
            let safeHref = href.markdownLinkSafeURL

            hasPlaceholders = true
            output.append(HTMLContentExtractor.linkOpenPlaceholder)
            output.append(collapsedInner)
            output.append(HTMLContentExtractor.linkMidPlaceholder)
            output.append(safeHref)
            output.append(HTMLContentExtractor.linkClosePlaceholder)
            lastWasSpace = false
        }

        private mutating func appendRuby(_ rubyElement: Element) {
            var baseBuffer = ""
            var emitted = false

            for node in rubyElement.getChildNodes() {
                if let textNode = node as? TextNode {
                    baseBuffer.append(textNode.getWholeText())
                    continue
                }
                guard let childElement = node as? Element else { continue }
                let childTag = childElement.tagName().lowercased()
                if childTag == "rp" {
                    continue
                }
                if childTag == "rt" {
                    let baseText = baseBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
                    let readingText = ((try? childElement.text()) ?? "")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    baseBuffer = ""
                    if !baseText.isEmpty && !readingText.isEmpty {
                        hasPlaceholders = true
                        output.append(HTMLContentExtractor.rubyOpenPlaceholder)
                        output.append(ArticleMarker.escape(baseText))
                        output.append(HTMLContentExtractor.rubyReadingPlaceholder)
                        output.append(ArticleMarker.escape(readingText))
                        output.append(HTMLContentExtractor.rubyClosePlaceholder)
                        emitted = true
                        lastWasSpace = false
                    } else if !baseText.isEmpty {
                        appendNormalizedText(baseText)
                        emitted = true
                    }
                    continue
                }
                if let innerText = try? childElement.text() {
                    baseBuffer.append(innerText)
                }
            }

            let trailing = baseBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trailing.isEmpty {
                appendNormalizedText(trailing)
                emitted = true
            }
            if emitted {
                lastWasSpace = false
            }
        }

        private mutating func appendNormalizedText(_ rawText: String) {
            guard !rawText.isEmpty else { return }
            let escaped = ArticleMarker.escape(rawText)
            for character in escaped {
                if character == "\n" {
                    consecutiveBreaks = 0
                    output.append("\n")
                    lastWasSpace = false
                } else if character == " " || character == "\t" || character == "\r" {
                    if !lastWasSpace && consecutiveBreaks == 0 {
                        output.append(" ")
                        lastWasSpace = true
                    }
                } else {
                    consecutiveBreaks = 0
                    output.append(character)
                    lastWasSpace = false
                }
            }
        }
    }
}
