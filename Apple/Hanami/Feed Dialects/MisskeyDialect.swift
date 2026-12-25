import Foundation

public nonisolated enum MisskeyDialect: FeedDialect {

    private static let customEmojiPattern =
        #"(?<![A-Za-z0-9]):(?=[A-Za-z0-9_+\-]*[A-Za-z_])[A-Za-z0-9_+\-]+(?:@[\w.\-]+)?:"#

    static let customEmojiRegex = try? NSRegularExpression(pattern: customEmojiPattern)

    private static let misskeyHostCache = MisskeyHostCache()

    public static func isProfileFeedPath(_ path: String) -> Bool {
        guard path.hasPrefix("/@"), path.hasSuffix(".rss") else { return false }
        let inner = path.dropFirst(2).dropLast(4)
        return !inner.isEmpty && !inner.contains("/")
    }

    public static func isMisskeyHost(_ rawHost: String) async -> Bool {
        let host = rawHost.lowercased()
        if let cached = await misskeyHostCache.value(for: host) {
            return cached
        }
        if let software = await FediverseDetector.softwareName(forHost: host) {
            let isMisskey = isMisskeySoftwareName(software)
            await misskeyHostCache.set(isMisskey, for: host)
            return isMisskey
        }
        let isMisskey = await probeMisskeyMeta(host: host)
        if let isMisskey {
            await misskeyHostCache.set(isMisskey, for: host)
            return isMisskey
        }
        return false
    }

    static func isMisskeySoftwareName(_ software: String) -> Bool {
        let lowered = software.lowercased()
        return lowered.contains("misskey") || lowered == "sharkey" || lowered == "firefish" || lowered == "cherrypick"
    }

    static func isMisskeyMetaResponse(statusCode: Int, data: Data) -> Bool {
        guard statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return false
        }
        return json["maxNoteTextLength"] != nil || json["features"] != nil
            || (json["version"] != nil && json["uri"] != nil)
    }

    private static func probeMisskeyMeta(host: String) async -> Bool? {
        guard let url = URL(string: "https://\(host)/api/meta") else { return false }
        var request = URLRequest.sakura(url: url, timeoutInterval: 4)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("{}".utf8)
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else { return nil }
            if httpResponse.statusCode >= 500 || httpResponse.statusCode == 429 { return nil }
            return isMisskeyMetaResponse(statusCode: httpResponse.statusCode, data: data)
        } catch {
            return nil
        }
    }

    static func matches(feedURL _: URL, feed: ParsedFeed) -> Bool {
        feed.generator?.hasPrefix("Misskey") == true
    }

    static func refineFeedTitle(_ title: String) -> String {
        withoutCustomEmoji(title)
    }

    /// Misskey titles every note "New note by …" and puts a content warning in the description.
    static func refine(_ article: ParsedArticle, feedURL _: URL) -> ParsedArticle {
        var refined = article
        refined.usesPageImage = false
        let note = withoutCustomEmoji(article.content ?? article.descriptionHTML ?? "")
        let noteText = FeedDialectText.plainText(fromHTML: note)
        let warning = article.content == nil ? nil : article.descriptionHTML
            .map { withoutCustomEmoji(FeedDialectText.plainText(fromHTML: $0)) }
            .flatMap { $0.isEmpty || $0 == noteText ? nil : $0 }
        if let warning {
            let label = "CW: \(warning)"
            refined.title = String(label.prefix(FeedDialectText.postTitleLength))
            refined.summary = "{{SPOILER}}\(ArticleMarker.escape(label)){{/SPOILER}}"
            refined.content = "<details class=\"sakura-spoiler\"><summary>\(FeedDialectText.escaped(label))</summary>\(note)</details>"
        } else {
            let fallbackTitle = emptyTextTitleIfNeeded(for: article)
            refined.title = FeedDialectText.postTitle(from: noteText) ?? fallbackTitle
            refined.summary = FeedDialectText.summary(fromHTML: note, baseURL: URL(string: article.url))
            refined.content = note.isEmpty ? nil : note
        }
        return refined
    }

    static func enrich(_ feed: ParsedFeed, feedURL: URL, feedID: Int64) async -> ParsedFeed {
        guard let host = feedURL.host?.lowercased() else { return feed }
        let existingURLs = (try? DatabaseManager.shared.existingArticleURLs(forFeedID: feedID)) ?? []
        let serverEmojis = await MisskeyEmojiStore.shared.emojis(forHost: host)

        let targets: [(index: Int, noteID: String, noteHost: String)] = feed.articles.enumerated().compactMap { index, article in
            guard !existingURLs.contains(article.url),
                  let articleURL = URL(string: article.url),
                  let noteID = MisskeyCommentsProvider.noteID(from: articleURL) else {
                return nil
            }
            return (index, noteID, articleURL.host?.lowercased() ?? host)
        }
        guard !targets.isEmpty else { return feed }

        var detailsByIndex: [Int: MisskeyNoteDetail] = [:]
        let maxConcurrent = 4
        var cursor = 0
        await withTaskGroup(of: (Int, MisskeyNoteDetail?).self) { group in
            while cursor < targets.count && cursor < maxConcurrent {
                let target = targets[cursor]
                cursor += 1
                group.addTask {
                    let detail = await MisskeyNoteAPI.fetchNote(host: target.noteHost, noteID: target.noteID)
                    return (target.index, detail)
                }
            }
            while let (index, detail) = await group.next() {
                if let detail { detailsByIndex[index] = detail }
                if cursor < targets.count {
                    let target = targets[cursor]
                    cursor += 1
                    group.addTask {
                        let detail = await MisskeyNoteAPI.fetchNote(host: target.noteHost, noteID: target.noteID)
                        return (target.index, detail)
                    }
                }
            }
        }

        var enriched = feed
        for target in targets {
            if let detail = detailsByIndex[target.index] {
                enriched.articles[target.index] = MisskeyNoteAPI.apply(
                    detail: detail,
                    to: enriched.articles[target.index],
                    serverEmojis: serverEmojis
                )
            } else {
                enriched.articles[target.index] = MisskeyNoteAPI.applyServerEmojis(
                    serverEmojis,
                    to: enriched.articles[target.index]
                )
            }
        }
        return enriched
    }

    static func emptyTextPostTitle(author: String?) -> String {
        if let author, !author.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "Post by \(author.trimmingCharacters(in: .whitespacesAndNewlines))"
        }
        return String(localized: "Misskey.MediaPost", table: "Feeds")
    }

    private static func emptyTextTitleIfNeeded(for article: ParsedArticle) -> String {
        let cleaned = withoutCustomEmoji(article.title)
        if cleaned.isEmpty || cleaned.hasPrefix("New note by ") {
            let suffix = cleaned.hasPrefix("New note by ") ? String(cleaned.dropFirst("New note by ".count)) : nil
            let author = article.author.map(withoutCustomEmoji).flatMap { $0.isEmpty ? nil : $0 } ?? suffix
            return emptyTextPostTitle(author: author)
        }
        return cleaned
    }

    static func withoutCustomEmoji(_ text: String) -> String {
        text.replacingOccurrences(of: customEmojiPattern, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private actor MisskeyHostCache {
        private var storage: [String: Bool] = [:]

        func value(for host: String) -> Bool? { storage[host] }

        func set(_ value: Bool, for host: String) { storage[host] = value }
    }
}
