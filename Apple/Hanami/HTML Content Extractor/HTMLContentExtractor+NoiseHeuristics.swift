import Foundation
import SwiftSoup

public nonisolated extension HTMLContentExtractor {

    /// Removes lists where most items are just links (likely navigation menus).
    static func removeMenuLists(from element: Element) {
        do {
            let lists = try element.select("ul, ol")
            for list in lists {
                let items = try list.select("li")
                guard items.size() > 2 else { continue }
                // Count link-bearing items instead of total <a>s so a
                // decorative <li> won't defeat the ratio check.
                var linkItems = 0
                for item in items where (try? item.select("a").first()) != nil {
                    linkItems += 1
                }
                guard linkItems >= 3 else { continue }
                let totalText = try list.text()
                let avgTextPerLinkItem = totalText.count / max(linkItems, 1)
                let linkDensity = Double(linkItems) / Double(items.size())
                if linkDensity >= 0.6 && avgTextPerLinkItem < 50 {
                    try list.remove()
                }
            }
        } catch {
        }
    }

    /// Removes "Related Articles" / "You May Also Like" style suggestion sections.
    static func removeSuggestionSections(from element: Element) {
        let suggestionHeadingPatterns = [
            "related", "recommended", "suggested", "you may also",
            "you might also", "more from", "more stories",
            "more articles", "don't miss", "also read",
            "read next", "read more", "trending", "popular",
            "most read", "top stories", "further reading",
            "editors' picks", "editor's pick", "latest news",
            "what to read next", "up next", "around the web"
        ]

        do {
            let totalParagraphCharacters = paragraphCharacterCount(in: element)
            let headings = try element.select("h2, h3, h4, h5, h6")
            for heading in headings {
                let text = (try? heading.text())?.lowercased() ?? ""
                let isSuggestionHeading = suggestionHeadingPatterns.contains { text.contains($0) }
                guard isSuggestionHeading else { continue }

                // A body-level heading like "Best Apple-related deals" has the whole article as its parent.
                if let parent = heading.parent(),
                   parent.tagName().lowercased() != "body",
                   !["article", "main"].contains(parent.tagName().lowercased()),
                   !holdsMostParagraphText(parent, of: totalParagraphCharacters) {
                    let parentLinks = (try? parent.select("a"))?.size() ?? 0
                    if parentLinks >= 2 {
                        try parent.remove()
                        continue
                    }
                }

                var sibling = try heading.nextElementSibling()
                try heading.remove()
                while let current = sibling {
                    let tag = current.tagName().lowercased()
                    if ["h1", "h2", "h3", "h4", "h5", "h6"].contains(tag) {
                        break
                    }
                    let next = try current.nextElementSibling()
                    try current.remove()
                    sibling = next
                }
            }
        } catch {
        }
    }

    private static let mediaTags: Set<String> = [
        "img", "picture", "video", "audio", "svg", "iframe", "source"
    ]

    private static let adBlockTags: Set<String> = ["p", "div", "span"]
    private static let toolbarTags: Set<String> = ["div", "nav", "section", "ul"]
    private static let shareClusterTags: Set<String> = ["div", "ul", "nav", "section", "aside"]
    private static let emptyContainerTags: Set<String> = ["div", "section", "aside", "header", "footer", "span"]

    private static let shareTargetPatterns = [
        "facebook.com/sharer", "facebook.com/share",
        "twitter.com/intent", "twitter.com/share",
        "twitter.com/home?status",
        "x.com/intent", "x.com/share",
        "linkedin.com/share", "linkedin.com/sharing",
        "pinterest.com/pin", "reddit.com/submit",
        "mailto:?", "sms:?", "whatsapp://send",
        "t.me/share", "telegram.me/share",
        "wa.me/?", "api.whatsapp.com/send",
        "javascript:window.print", "window.print()",
        "service.weibo.com", "bsky.app/intent/compose"
    ]

    private struct SubtreeMetrics {
        var nonWhitespaceCharacters = 0
        var totalCharacters = 0
        var hasMedia = false
        var anchorCount = 0
        var buttonCount = 0
        var paragraphCount = 0
        var shareAnchorCount = 0
        var hasUnvisitedMarkup = false

        mutating func add(_ other: SubtreeMetrics) {
            hasUnvisitedMarkup = hasUnvisitedMarkup || other.hasUnvisitedMarkup
            nonWhitespaceCharacters += other.nonWhitespaceCharacters
            totalCharacters += other.totalCharacters
            hasMedia = hasMedia || other.hasMedia
            anchorCount += other.anchorCount
            buttonCount += other.buttonCount
            paragraphCount += other.paragraphCount
            shareAnchorCount += other.shareAnchorCount
        }
    }

    static func removeBottomUpNoise(from root: Element) {
        for child in root.children().array() {
            _ = sweepBottomUpNoise(child)
        }
    }

    private static func sweepBottomUpNoise(_ element: Element, depth: Int = 0) -> SubtreeMetrics {
        var metrics = SubtreeMetrics()
        guard depth < maxTraversalDepth else {
            metrics.hasUnvisitedMarkup = true
            return metrics
        }
        let tagName = element.tagName().lowercased()

        if mediaTags.contains(tagName) {
            metrics.hasMedia = true
        }
        if tagName == "a" {
            metrics.anchorCount = 1
            if let href = try? element.attr("href"), !href.isEmpty {
                let loweredHref = href.lowercased()
                if shareTargetPatterns.contains(where: loweredHref.contains) {
                    metrics.shareAnchorCount = 1
                }
            }
        } else if tagName == "button" {
            metrics.buttonCount = 1
        } else if tagName == "p" {
            metrics.paragraphCount = 1
        }

        for node in element.getChildNodes() {
            if let textNode = node as? TextNode {
                let wholeText = textNode.getWholeText()
                for character in wholeText {
                    if !character.isWhitespace {
                        metrics.nonWhitespaceCharacters += 1
                    }
                    metrics.totalCharacters += 1
                }
            } else if let childElement = node as? Element {
                metrics.add(sweepBottomUpNoise(childElement, depth: depth + 1))
            }
        }

        // What lies past the depth limit was not measured, so nothing above it is judged.
        guard !metrics.hasUnvisitedMarkup else { return metrics }

        if emptyContainerTags.contains(tagName),
           metrics.nonWhitespaceCharacters == 0,
           !metrics.hasMedia {
            try? element.remove()
            return SubtreeMetrics()
        }

        if adBlockTags.contains(tagName),
           metrics.nonWhitespaceCharacters > 0,
           metrics.nonWhitespaceCharacters <= 45,
           !metrics.hasMedia,
           let text = try? element.text(),
           isAdvertisementText(text) {
            try? element.remove()
            return SubtreeMetrics()
        }

        let actionableCount = metrics.anchorCount + metrics.buttonCount
        if toolbarTags.contains(tagName),
           actionableCount >= 3,
           metrics.paragraphCount == 0 {
            let text = ((try? element.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if text.count / max(actionableCount, 1) <= 4 {
                try? element.remove()
                return SubtreeMetrics()
            }
        }

        if shareClusterTags.contains(tagName),
           metrics.anchorCount >= 2,
           metrics.shareAnchorCount >= 2,
           metrics.shareAnchorCount * 2 >= metrics.anchorCount,
           metrics.paragraphCount <= 1 {
            try? element.remove()
            return SubtreeMetrics()
        }

        return metrics
    }
}
