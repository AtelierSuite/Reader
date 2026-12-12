import Foundation

public nonisolated enum InlineImageMarkup {

    public static let openMarker = "{{INLINEIMG}}"
    public static let closeMarker = "{{/INLINEIMG}}"

    public enum Segment: Equatable, Sendable {
        case text(String)
        case image(url: URL, alt: String?)
    }

    private static let markerRegex = try? NSRegularExpression(
        pattern: #"\{\{INLINEIMG\}\}(.+?)\{\{/INLINEIMG\}\}"#
    )

    public static func containsInlineImages(_ text: String) -> Bool {
        text.contains(openMarker)
    }

    public static func segments(from text: String) -> [Segment] {
        guard containsInlineImages(text), let regex = markerRegex else {
            return text.isEmpty ? [] : [.text(text)]
        }

        let (nsText, matches) = ArticleMarker.regexMatches(of: regex, in: text)
        guard !matches.isEmpty else {
            return text.isEmpty ? [] : [.text(text)]
        }

        var result: [Segment] = []
        var lastEnd = 0

        for match in matches {
            if match.range.location > lastEnd {
                let before = nsText.substring(
                    with: NSRange(location: lastEnd, length: match.range.location - lastEnd)
                )
                if !before.isEmpty {
                    result.append(.text(before))
                }
            }
            let payload = nsText.substring(with: match.range(at: 1))
            let parts = payload.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
            let urlString = parts.first.map(String.init) ?? ""
            let altText = parts.count > 1 ? String(parts[1]) : nil
            if let url = URL(string: urlString) {
                result.append(.image(url: url, alt: altText?.isEmpty == true ? nil : altText))
            } else if let altText, !altText.isEmpty {
                result.append(.text(altText))
            }
            lastEnd = match.range.location + match.range.length
        }

        if lastEnd < nsText.length {
            let after = nsText.substring(from: lastEnd)
            if !after.isEmpty {
                result.append(.text(after))
            }
        }

        return result
    }

    public static func strippingImages(_ text: String) -> String {
        guard containsInlineImages(text) else { return text }
        return segments(from: text).map { segment in
            switch segment {
            case .text(let value): value
            case .image(_, let alt): alt ?? ""
            }
        }.joined()
    }
}
