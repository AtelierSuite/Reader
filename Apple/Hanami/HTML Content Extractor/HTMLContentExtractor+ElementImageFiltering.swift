import Foundation
import SwiftSoup

public nonisolated extension HTMLContentExtractor {

    private static let elementSmallSingleAxisLimit = 150
    private static let elementSmallSquareLimit = 160
    private static let elementTinyAxisLimit = 80
    private static let sizesSmallPixelLimit = 150

    private static let authorLinkPathSegments: Set<String> = [
        "author", "authors", "auteur", "auteurs",
        "redactie", "verslaggever", "journalist",
        "contributor", "contributors", "writers",
        "staff", "people", "profile"
    ]

    private static let nonContentImageClassTokens: Set<String> = [
        "avatar", "avatars", "headshot", "headshots",
        "author-photo", "author-image", "author-avatar", "author-pic",
        "byline-image", "byline-avatar", "byline-photo",
        "profile-pic", "profile-image", "profile-photo",
        "user-photo", "user-avatar", "reporter-image"
    ]

    private static let authorAltPrefixes = [
        "photo of ", "picture of ", "portrait of ", "image of ",
        "avatar of ", "avatar ", "headshot of ", "headshot ",
        "foto van ", "portret van ", "profielfoto van ", "afbeelding van "
    ]

    private static let authorAltSuffixes = [
        " avatar", " headshot", " portrait", " photo", " profile"
    ]

    static func removeAuthorAvatarImages(from element: Element, author: String?) {
        guard let author else { return }
        let authorNames = normalizedAuthorNames(from: author)
        guard !authorNames.isEmpty else { return }
        guard let images = try? element.select("img, amp-img").array() else { return }
        for image in images {
            guard image.parent() != nil else { continue }
            let altText = ((try? image.attr("alt")) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            guard !altText.isEmpty, altMatchesAuthor(altText, authorNames: authorNames) else {
                continue
            }
            if let parent = image.parent(), parent.tagName().lowercased() == "picture" {
                try? parent.remove()
            } else {
                try? image.remove()
            }
        }
    }

    private static func normalizedAuthorNames(from author: String) -> [String] {
        var normalized = author.lowercased()
        for separator in [" and ", " & ", " en ", ";", "|"] {
            normalized = normalized.replacingOccurrences(of: separator, with: ",")
        }
        return normalized
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count >= 4 }
    }

    private static func altMatchesAuthor(_ altText: String, authorNames: [String]) -> Bool {
        for name in authorNames {
            if altText == name { return true }
            for prefix in authorAltPrefixes where altText == prefix + name {
                return true
            }
            for suffix in authorAltSuffixes where altText == name + suffix {
                return true
            }
        }
        return false
    }

    static func isLikelyContentImage(_ url: String, element: Element) -> Bool {
        guard isLikelyContentImage(url) else { return false }
        let imageElement = resolvedImageElement(from: element)
        if isDecorativeElement(imageElement) { return false }
        if hasSmallDeclaredDimensions(imageElement) { return false }
        if hasSmallSizesAttribute(imageElement) { return false }
        if hasNonContentImageClasses(element) || hasNonContentImageClasses(imageElement) {
            return false
        }
        if isInsideAuthorLink(element) { return false }
        return true
    }

    private static func resolvedImageElement(from element: Element) -> Element {
        if element.tagName().lowercased() == "picture",
           let nested = try? element.select("img, amp-img").first() {
            return nested
        }
        return element
    }

    private static func isDecorativeElement(_ element: Element) -> Bool {
        if let role = try? element.attr("role"), role.lowercased() == "presentation" {
            return true
        }
        if let ariaHidden = try? element.attr("aria-hidden"), ariaHidden.lowercased() == "true" {
            return true
        }
        return false
    }

    private static func hasSmallDeclaredDimensions(_ element: Element) -> Bool {
        let widthValue = parsePixelAttribute("width", on: element)
        let heightValue = parsePixelAttribute("height", on: element)
        if let widthValue, let heightValue {
            if max(widthValue, heightValue) <= elementSmallSquareLimit {
                return true
            }
            if min(widthValue, heightValue) <= elementTinyAxisLimit {
                return true
            }
            return false
        }
        if let widthValue, widthValue <= elementSmallSingleAxisLimit {
            return true
        }
        if let heightValue, heightValue <= elementSmallSingleAxisLimit {
            return true
        }
        return false
    }

    private static func parsePixelAttribute(_ name: String, on element: Element) -> Int? {
        guard let raw = try? element.attr(name) else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty, !trimmed.hasSuffix("%") else { return nil }
        let numeric = trimmed.hasSuffix("px") ? String(trimmed.dropLast(2)) : trimmed
        guard let parsed = Double(numeric), parsed > 0 else { return nil }
        return Int(parsed.rounded())
    }

    private static func hasSmallSizesAttribute(_ element: Element) -> Bool {
        guard let raw = try? element.attr("sizes") else { return false }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return false }
        var maxPixels = 0
        for entry in trimmed.split(separator: ",") {
            guard let lengthToken = entry.split(whereSeparator: \.isWhitespace).last else {
                return false
            }
            let lengthString = String(lengthToken)
            guard lengthString.hasSuffix("px"),
                  let pixels = Double(lengthString.dropLast(2)),
                  pixels > 0 else {
                return false
            }
            maxPixels = max(maxPixels, Int(pixels.rounded()))
        }
        return maxPixels > 0 && maxPixels <= sizesSmallPixelLimit
    }

    private static func hasNonContentImageClasses(_ element: Element) -> Bool {
        let candidates = [element, element.parent()].compactMap { $0 }
        for candidate in candidates {
            let classAttribute = ((try? candidate.attr("class")) ?? "").lowercased()
            let identifierAttribute = ((try? candidate.attr("id")) ?? "").lowercased()
            let testIdentifier = ((try? candidate.attr("data-testid")) ?? "").lowercased()
            let combined = "\(classAttribute) \(identifierAttribute) \(testIdentifier)"
            for token in combined.split(whereSeparator: \.isWhitespace) {
                let normalized = token.replacingOccurrences(of: "_", with: "-")
                if nonContentImageClassTokens.contains(normalized) {
                    return true
                }
                for segment in normalized.split(separator: "-") where nonContentImageClassTokens.contains(String(segment)) {
                    return true
                }
            }
        }
        return false
    }

    private static func isInsideAuthorLink(_ element: Element) -> Bool {
        var current: Element? = element
        for _ in 0..<3 {
            guard let node = current else { break }
            if node.tagName().lowercased() == "a",
               let href = try? node.attr("href"),
               !href.isEmpty,
               hrefLooksLikeAuthorProfile(href) {
                return true
            }
            current = node.parent()
        }
        return false
    }

    private static func hrefLooksLikeAuthorProfile(_ href: String) -> Bool {
        let lowered = href.lowercased()
        let pathOnly: String
        if let schemeRange = lowered.range(of: "://") {
            let remainder = lowered[schemeRange.upperBound...]
            if let slashIndex = remainder.firstIndex(of: "/") {
                pathOnly = String(remainder[slashIndex...])
            } else {
                return false
            }
        } else {
            pathOnly = lowered
        }
        let withoutQuery = pathOnly.split(separator: "?", maxSplits: 1).first.map(String.init) ?? pathOnly
        let segments = withoutQuery.split(separator: "/").map(String.init)
        for index in segments.indices {
            if authorLinkPathSegments.contains(segments[index]), index + 1 < segments.count {
                return true
            }
        }
        return false
    }
}
