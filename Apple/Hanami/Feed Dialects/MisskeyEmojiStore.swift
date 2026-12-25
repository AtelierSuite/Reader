import Foundation

public actor MisskeyEmojiStore {

    public static let shared = MisskeyEmojiStore()

    private struct CachedHostEmojis {
        let emojis: [String: String]
        let fetchedAt: Date
    }

    private struct EmojiListResponse: Decodable {
        let emojis: [EmojiEntry]
    }

    private struct EmojiEntry: Decodable {
        let name: String
        let url: String
    }

    private static let cacheTTL: TimeInterval = 6 * 3600
    private var cache: [String: CachedHostEmojis] = [:]

    public func emojis(forHost rawHost: String) async -> [String: String] {
        let host = rawHost.lowercased()
        if let entry = cache[host], Date().timeIntervalSince(entry.fetchedAt) < Self.cacheTTL {
            return entry.emojis
        }
        guard let url = URL(string: "https://\(host)/api/emojis") else { return [:] }
        var request = URLRequest.sakura(url: url, timeoutInterval: 6)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else { return [:] }
            if httpResponse.statusCode == 200,
               let decoded = try? JSONDecoder().decode(EmojiListResponse.self, from: data) {
                var map: [String: String] = [:]
                for entry in decoded.emojis where !entry.name.isEmpty && !entry.url.isEmpty {
                    map[entry.name] = entry.url
                }
                cache[host] = CachedHostEmojis(emojis: map, fetchedAt: Date())
                return map
            }
            if httpResponse.statusCode < 500 && httpResponse.statusCode != 429 {
                cache[host] = CachedHostEmojis(emojis: [:], fetchedAt: Date())
            }
        } catch {
        }
        return [:]
    }

    nonisolated static func mergedEmojis(
        server: [String: String],
        note: [String: String]? = nil,
        user: [String: String]? = nil
    ) -> [String: String] {
        var merged = server
        if let user {
            for (name, url) in user where !url.isEmpty {
                merged[name] = url
            }
        }
        if let note {
            for (name, url) in note where !url.isEmpty {
                merged[name] = url
            }
        }
        return merged
    }

    nonisolated static func lookupURL(forShortcode rawShortcode: String, in emojis: [String: String]) -> String? {
        let trimmed = rawShortcode.trimmingCharacters(in: CharacterSet(charactersIn: ":"))
        guard !trimmed.isEmpty else { return nil }
        if let direct = emojis[trimmed], !direct.isEmpty {
            return direct
        }
        if trimmed.hasSuffix("@.") {
            let localName = String(trimmed.dropLast(2))
            if let local = emojis[localName], !local.isEmpty {
                return local
            }
        }
        return nil
    }

    nonisolated static func resolveInlineMarkup(_ text: String, emojis: [String: String]) -> String {
        guard text.contains(":"), let regex = MisskeyDialect.customEmojiRegex else { return text }
        let nsText = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        guard !matches.isEmpty else { return text }

        var output = ""
        var lastEnd = 0
        for match in matches {
            if match.range.location > lastEnd {
                output += nsText.substring(with: NSRange(location: lastEnd, length: match.range.location - lastEnd))
            }
            let shortcode = nsText.substring(with: match.range)
            if let url = lookupURL(forShortcode: shortcode, in: emojis) {
                let safeAlt = shortcode.replacingOccurrences(of: "|", with: "")
                output += "\(InlineImageMarkup.openMarker)\(url)|\(safeAlt)\(InlineImageMarkup.closeMarker)"
            }
            lastEnd = match.range.location + match.range.length
        }
        if lastEnd < nsText.length {
            output += nsText.substring(from: lastEnd)
        }
        return output.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Replaces `:shortcode:` tokens only in text outside HTML tags so URLs and attributes are untouched.
    nonisolated static func resolveHTML(_ html: String, emojis: [String: String]) -> String {
        guard html.contains(":"), let regex = MisskeyDialect.customEmojiRegex else { return html }
        var result = ""
        var cursor = html.startIndex

        while cursor < html.endIndex {
            if let tagStart = html[cursor...].firstIndex(of: "<") {
                if tagStart > cursor {
                    let textChunk = String(html[cursor..<tagStart])
                    result += replaceShortcodesInTextChunk(textChunk, regex: regex, emojis: emojis)
                }
                if let tagEnd = html[tagStart...].firstIndex(of: ">") {
                    let nextIndex = html.index(after: tagEnd)
                    result += html[tagStart..<nextIndex]
                    cursor = nextIndex
                } else {
                    result += html[tagStart...]
                    cursor = html.endIndex
                }
            } else {
                let textChunk = String(html[cursor...])
                result += replaceShortcodesInTextChunk(textChunk, regex: regex, emojis: emojis)
                cursor = html.endIndex
            }
        }
        return result
    }

    nonisolated private static func replaceShortcodesInTextChunk(
        _ chunk: String,
        regex: NSRegularExpression,
        emojis: [String: String]
    ) -> String {
        let nsChunk = chunk as NSString
        let matches = regex.matches(in: chunk, range: NSRange(location: 0, length: nsChunk.length))
        guard !matches.isEmpty else { return chunk }

        var output = ""
        var lastEnd = 0
        for match in matches {
            if match.range.location > lastEnd {
                output += nsChunk.substring(with: NSRange(location: lastEnd, length: match.range.location - lastEnd))
            }
            let shortcode = nsChunk.substring(with: match.range)
            if let url = lookupURL(forShortcode: shortcode, in: emojis) {
                let escapedURL = FeedDialectText.escaped(url)
                let escapedAlt = FeedDialectText.escaped(shortcode)
                output += "<img class=\"emoji\" src=\"\(escapedURL)\" alt=\"\(escapedAlt)\">"
            }
            lastEnd = match.range.location + match.range.length
        }
        if lastEnd < nsChunk.length {
            output += nsChunk.substring(from: lastEnd)
        }
        return output
    }
}
