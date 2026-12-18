import Foundation
import SwiftSoup

public nonisolated extension HTMLContentExtractor {

    static let noiseSelectors: [String] = NoiseData.selectors

    /// `.global` strips broadly across the document; `.local` is conservative inside an already-selected article.
    enum NoiseScope {
        case global
        case local
    }

    static func removeNoise(from element: Element) {
        removeNoise(from: element, scope: .global)
    }

    static func removeNoise(from element: Element, scope: NoiseScope) {
        NoiseSelectorMatcher.shared.removeMatches(from: element)

        removeStandaloneTimeElements(from: element)
        removeNoiseByClassPatterns(from: element, scope: scope)
        if scope == .global {
            removeMenuLists(from: element)
            removeSuggestionSections(from: element)
        }
        removeBottomUpNoise(from: element)
    }

    private static let classPatternContainerTags: Set<String> = ["div", "section", "aside", "ul", "ol"]

    private static func removeNoiseByClassPatterns(
        from element: Element,
        scope: NoiseScope = .global
    ) {
        let totalParagraphCharacters = paragraphCharacterCount(in: element)
        let matcher = scope == .local ? NoiseClassPatternMatcher.local : NoiseClassPatternMatcher.global
        var matchedElements: [Element] = []
        collectNoiseClassPatternMatches(
            in: element,
            matcher: matcher,
            totalParagraphCharacters: totalParagraphCharacters,
            into: &matchedElements
        )
        for matched in matchedElements {
            try? matched.remove()
        }
    }

    static let maxTraversalDepth = 256

    private static func collectNoiseClassPatternMatches(
        in container: Element,
        matcher: NoiseClassPatternMatcher,
        totalParagraphCharacters: Int,
        depth: Int = 0,
        into matchedElements: inout [Element]
    ) {
        guard depth < maxTraversalDepth else { return }
        for child in container.children().array() {
            let tagName = child.tagName().lowercased()
            if classPatternContainerTags.contains(tagName),
               matcher.matches(child),
               !holdsMostParagraphText(child, of: totalParagraphCharacters) {
                matchedElements.append(child)
                continue
            }
            collectNoiseClassPatternMatches(
                in: child,
                matcher: matcher,
                totalParagraphCharacters: totalParagraphCharacters,
                depth: depth + 1,
                into: &matchedElements
            )
        }
    }

    /// Datelines leak into the body as orphan lines; dates inside sentences are prose.
    private static func removeStandaloneTimeElements(from element: Element) {
        let timeElements = (try? element.select("time").array()) ?? []
        for timeElement in timeElements {
            guard let parent = timeElement.parent() else { continue }
            let timeText = ((try? timeElement.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let parentText = ((try? parent.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if timeText == parentText {
                try? timeElement.remove()
            }
        }
    }

    /// Layout wrappers can carry noise-like class names (Future plc's main
    /// column is `widget-area`), so never strip the bulk of the prose.
    static func holdsMostParagraphText(_ element: Element, of total: Int) -> Bool {
        guard total >= 500 else { return false }
        return paragraphCharacterCount(in: element) * 2 > total
    }

    static func paragraphCharacterCount(in element: Element) -> Int {
        var total = 0
        accumulateParagraphCharacters(in: element, total: &total)
        return total
    }

    private static func accumulateParagraphCharacters(in container: Element, depth: Int = 0, total: inout Int) {
        guard depth < maxTraversalDepth else { return }
        for child in container.children().array() {
            if child.tagName().lowercased() == "p" {
                total += (try? child.text().count) ?? 0
            } else {
                accumulateParagraphCharacters(in: child, depth: depth + 1, total: &total)
            }
        }
    }

    /// Returns true when the trimmed, lowercased text matches a known ad label.
    static func isAdvertisementText(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return NoiseData.advertisementTextPatterns.contains(trimmed)
    }

}
