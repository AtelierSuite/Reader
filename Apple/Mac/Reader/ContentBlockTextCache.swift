import Foundation

/// Parses a block's inline Markdown once instead of on every render of the reader.
enum ContentBlockTextCache {

    // NSCache is thread-safe.
    nonisolated(unsafe) private static let cache: NSCache<NSString, Entry> = {
        let cache = NSCache<NSString, Entry>()
        cache.countLimit = 2000
        return cache
    }()

    private final class Entry {
        let text: AttributedString
        init(text: AttributedString) { self.text = text }
    }

    static func attributedText(for text: String) -> AttributedString {
        if let cached = cache.object(forKey: text as NSString) {
            return cached.text
        }
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        let parsed = (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
        cache.setObject(Entry(text: parsed), forKey: text as NSString)
        return parsed
    }
}
