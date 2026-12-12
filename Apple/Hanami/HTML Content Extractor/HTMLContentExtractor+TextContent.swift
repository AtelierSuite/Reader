import Foundation
import SwiftSoup

public nonisolated extension HTMLContentExtractor {

    static let imgOpenPlaceholder = "{{SAKURA_IMG_OPEN}}"
    static let imgClosePlaceholder = "{{SAKURA_IMG_CLOSE}}"
    static let inlineImgOpenPlaceholder = "{{SAKURA_INLINEIMG_OPEN}}"
    static let inlineImgClosePlaceholder = "{{SAKURA_INLINEIMG_CLOSE}}"
    static let imgLinkOpenPlaceholder = "{{SAKURA_IMGLINK_OPEN}}"
    static let imgLinkClosePlaceholder = "{{SAKURA_IMGLINK_CLOSE}}"
    static let linkOpenPlaceholder = "{{SAKURA_LINK_OPEN}}"
    static let linkMidPlaceholder = "{{SAKURA_LINK_MID}}"
    static let linkClosePlaceholder = "{{SAKURA_LINK_CLOSE}}"
    static let boldOpenPlaceholder = "{{SAKURA_BOLD_OPEN}}"
    static let boldClosePlaceholder = "{{SAKURA_BOLD_CLOSE}}"
    static let italicOpenPlaceholder = "{{SAKURA_ITALIC_OPEN}}"
    static let italicClosePlaceholder = "{{SAKURA_ITALIC_CLOSE}}"
    static let supOpenPlaceholder = "{{SAKURA_SUP_OPEN}}"
    static let supClosePlaceholder = "{{SAKURA_SUP_CLOSE}}"
    static let subOpenPlaceholder = "{{SAKURA_SUB_OPEN}}"
    static let subClosePlaceholder = "{{SAKURA_SUB_CLOSE}}"
    static let codeOpenPlaceholder = "{{SAKURA_CODE_OPEN}}"
    static let codeClosePlaceholder = "{{SAKURA_CODE_CLOSE}}"
    static let rubyOpenPlaceholder = "{{SAKURA_RUBY_OPEN}}"
    static let rubyReadingPlaceholder = "{{SAKURA_RUBY_READING}}"
    static let rubyClosePlaceholder = "{{SAKURA_RUBY_CLOSE}}"

    static let doubleLFPlaceholder = "{{SAKURA_DOUBLE_LF}}"
    static let singleLFPlaceholder = "{{SAKURA_SINGLE_LF}}"

    /// Extracts text from a block element, preserving `<br>` as newlines and `<a>` as Markdown links.
    static func textContent(of element: Element, baseURL: URL? = nil) throws -> String {
        let (walked, hasPlaceholders) = extractTextByWalkingDOM(from: element, baseURL: baseURL)
        guard !walked.isEmpty else { return "" }
        var text: String
        if hasPlaceholders {
            text = convertPlaceholdersToMarkdown(walked)
            if text.contains("{{SUP}}") || text.contains("{{SUB}}") {
                text = stripInvalidURLSupSub(text)
            }
        } else {
            text = walked.markdownEscaped
        }
        text = normalizeExtractedText(text)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Rewrites lazy-loaded `<img>`/`<amp-img>` so `src` holds the best URL.
    static func promoteLazyImageSources(in element: Element) {
        guard let images = try? element.select("img, amp-img") else { return }
        for image in images {
            let currentSrc = (try? image.attr("src")) ?? ""
            let currentValid = !currentSrc.isEmpty
                && !currentSrc.hasPrefix("data:")
                && isLikelyContentImage(currentSrc)
            if currentValid { continue }
            guard let best = bestImageURL(from: image), !best.isEmpty else {
                continue
            }
            _ = try? image.attr("src", best)
        }
    }

    /// Replaces image elements in the DOM with text-only placeholders, keeping wrapping anchors.
    static func replaceImagesInDOM(in element: Element, baseURL: URL?) {
        guard let images = try? element.select("img, amp-img, picture") else {
            return
        }
        for image in images {
            guard image.parent() != nil else { continue }
            guard let rawSrc = bestImageURL(from: image), !rawSrc.isEmpty,
                  isLikelyContentImage(rawSrc, element: image),
                  let resolved = resolveURL(rawSrc, against: baseURL) else {
                _ = try? image.remove()
                continue
            }
            var target: Element = image
            var linkSuffix = ""
            if let parent = image.parent(),
               parent.tagName().lowercased() == "a",
               parent.children().size() == 1,
               let href = try? parent.attr("href"),
               !href.isEmpty,
               let resolvedHref = resolveURL(href, against: baseURL) {
                linkSuffix = "\(imgLinkOpenPlaceholder)\(resolvedHref)\(imgLinkClosePlaceholder)"
                target = parent
            }
            let placeholder = "\(imgOpenPlaceholder)\(resolved)\(linkSuffix)\(imgClosePlaceholder)"
            do {
                try target.before(placeholder)
                try target.remove()
            } catch {
                _ = try? target.remove()
            }
        }
    }
}
