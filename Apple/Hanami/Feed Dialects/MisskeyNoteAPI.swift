import Foundation

nonisolated struct MisskeyNoteDetail: Decodable, Sendable {
    let id: String
    let text: String?
    let cw: String?
    let emojis: [String: String]?
    let files: [MisskeyDriveFile]?
    let reactions: [String: Int]?
    let renoteCount: Int?
    let repliesCount: Int?
    let user: MisskeyNoteUser?
}

nonisolated struct MisskeyDriveFile: Decodable, Sendable {
    let id: String?
    let type: String?
    let url: String?
    let thumbnailUrl: String?
    let isSensitive: Bool?
    let comment: String?
    let properties: MisskeyFileProperties?
}

nonisolated struct MisskeyFileProperties: Decodable, Sendable {
    let width: Double?
    let height: Double?
}

nonisolated struct MisskeyNoteUser: Decodable, Sendable {
    let name: String?
    let username: String?
    let host: String?
    let emojis: [String: String]?
}

nonisolated enum MisskeyNoteAPI {

    static func fetchNote(host: String, noteID: String) async -> MisskeyNoteDetail? {
        guard let url = URL(string: "https://\(host)/api/notes/show") else { return nil }
        var request = URLRequest.sakura(url: url, timeoutInterval: 6)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["noteId": noteID])
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else {
            return nil
        }
        return try? JSONDecoder().decode(MisskeyNoteDetail.self, from: data)
    }

    static func apply(
        detail: MisskeyNoteDetail,
        to article: ParsedArticle,
        serverEmojis: [String: String] = [:]
    ) -> ParsedArticle {
        var enriched = article
        let emojis = MisskeyEmojiStore.mergedEmojis(
            server: serverEmojis,
            note: detail.emojis,
            user: detail.user?.emojis
        )

        if let rawUserName = detail.user?.name?.trimmingCharacters(in: .whitespacesAndNewlines),
           !rawUserName.isEmpty {
            let resolvedAuthor = MisskeyEmojiStore.resolveInlineMarkup(rawUserName, emojis: emojis)
            if !resolvedAuthor.isEmpty {
                enriched.author = resolvedAuthor
            }
        }

        let files = detail.files ?? []

        let imageURLs = files.compactMap { file -> String? in
            guard file.type?.lowercased().hasPrefix("image/") == true else { return nil }
            return nonEmptyURL(file.url) ?? nonEmptyURL(file.thumbnailUrl)
        }
        let firstThumbnail = imageURLs.first
            ?? files.compactMap { nonEmptyURL($0.thumbnailUrl) }.first
        if let firstThumbnail {
            enriched.imageURL = firstThumbnail
        }
        if imageURLs.count > 1 {
            enriched.carouselImageURLs = imageURLs
        }

        let sensitiveLabel = String(localized: "Misskey.SensitiveMedia", table: "Feeds")
        let publicFiles = files.filter { $0.isSensitive != true }
        let sensitiveFiles = files.filter { $0.isSensitive == true }

        let noteBodyHTML: String = {
            if let rawText = detail.text?.trimmingCharacters(in: .whitespacesAndNewlines), !rawText.isEmpty {
                let paragraphHTML = RSSParser.paragraphHTML(fromPlainText: rawText)
                return MisskeyEmojiStore.resolveHTML(paragraphHTML, emojis: emojis)
            }
            if let originalHTML = article.descriptionHTML, !originalHTML.isEmpty,
               (detail.cw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return MisskeyEmojiStore.resolveHTML(originalHTML, emojis: emojis)
            }
            return enriched.content ?? ""
        }()

        let publicMediaHTML = mediaHTML(for: publicFiles, skippingURLsPresentIn: noteBodyHTML)
        let sensitiveMediaHTML = mediaHTML(for: sensitiveFiles, skippingURLsPresentIn: noteBodyHTML)

        var combinedContent = noteBodyHTML
        if !publicMediaHTML.isEmpty {
            combinedContent += publicMediaHTML
        }
        if !sensitiveMediaHTML.isEmpty {
            combinedContent += "<details class=\"sakura-spoiler\"><summary>\(FeedDialectText.escaped(sensitiveLabel))</summary>\(sensitiveMediaHTML)</details>"
        }

        let rawWarning = detail.cw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !rawWarning.isEmpty {
            let resolvedWarning = MisskeyEmojiStore.resolveInlineMarkup(rawWarning, emojis: emojis)
            let label = resolvedWarning.isEmpty ? "CW" : "CW: \(resolvedWarning)"
            let plainLabel = InlineImageMarkup.strippingImages(label)
            enriched.title = InlineImageMarkup.containsInlineImages(label)
                ? label
                : String(plainLabel.prefix(FeedDialectText.postTitleLength))
            enriched.summary = "{{SPOILER}}\(ArticleMarker.escape(label)){{/SPOILER}}"
            let warningHTML = MisskeyEmojiStore.resolveHTML(FeedDialectText.escaped(rawWarning), emojis: emojis)
            combinedContent = "<details class=\"sakura-spoiler\"><summary>CW: \(warningHTML)</summary>\(combinedContent)</details>"
        } else if !sensitiveFiles.isEmpty {
            enriched.summary = "{{SPOILER}}\(ArticleMarker.escape(sensitiveLabel)){{/SPOILER}}"
        } else if let rawText = detail.text?.trimmingCharacters(in: .whitespacesAndNewlines), !rawText.isEmpty {
            let resolvedSummary = MisskeyEmojiStore.resolveInlineMarkup(rawText, emojis: emojis)
            enriched.summary = resolvedSummary.isEmpty ? nil : resolvedSummary
        }

        enriched.content = combinedContent.isEmpty ? nil : combinedContent

        let rawText = (detail.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if rawWarning.isEmpty {
            let resolvedInlineText = MisskeyEmojiStore.resolveInlineMarkup(rawText, emojis: emojis)
            if !resolvedInlineText.isEmpty {
                enriched.title = InlineImageMarkup.containsInlineImages(resolvedInlineText)
                    ? resolvedInlineText
                    : (FeedDialectText.postTitle(from: resolvedInlineText) ?? resolvedInlineText)
            } else {
                let authorLabel = emptyPostAuthorLabel(detail: detail, article: enriched)
                enriched.title = MisskeyDialect.emptyTextPostTitle(author: authorLabel)
            }
        }

        return enriched
    }

    static func applyServerEmojis(
        _ serverEmojis: [String: String],
        to article: ParsedArticle
    ) -> ParsedArticle {
        guard !serverEmojis.isEmpty else { return article }
        var resolved = article
        if let author = article.author, author.contains(":") {
            resolved.author = MisskeyEmojiStore.resolveInlineMarkup(author, emojis: serverEmojis)
        }
        if let rawHTML = article.content ?? article.descriptionHTML, rawHTML.contains(":") {
            let resolvedHTML = MisskeyEmojiStore.resolveHTML(rawHTML, emojis: serverEmojis)
            resolved.content = resolvedHTML.isEmpty ? nil : resolvedHTML
            let plainText = FeedDialectText.plainText(fromHTML: rawHTML)
            let resolvedSummary = MisskeyEmojiStore.resolveInlineMarkup(plainText, emojis: serverEmojis)
            if !resolvedSummary.isEmpty {
                resolved.summary = resolvedSummary
                resolved.title = InlineImageMarkup.containsInlineImages(resolvedSummary)
                    ? resolvedSummary
                    : (FeedDialectText.postTitle(from: resolvedSummary) ?? resolved.title)
            }
        }
        return resolved
    }

    private static func emptyPostAuthorLabel(detail: MisskeyNoteDetail, article: ParsedArticle) -> String? {
        if let name = detail.user?.name.map(MisskeyDialect.withoutCustomEmoji), !name.isEmpty {
            return name
        }
        if let username = detail.user?.username, !username.isEmpty {
            return "@\(username)"
        }
        return article.author
    }

    private static func mediaHTML(
        for files: [MisskeyDriveFile],
        skippingURLsPresentIn existingHTML: String
    ) -> String {
        var chunks: [String] = []
        for file in files {
            let mimeType = (file.type ?? "").lowercased()
            guard let sourceURL = nonEmptyURL(file.url) else { continue }
            if existingHTML.contains(sourceURL) { continue }
            if mimeType.hasPrefix("image/") {
                let alt = FeedDialectText.escaped(file.comment ?? "")
                chunks.append("<figure><img src=\"\(FeedDialectText.escaped(sourceURL))\" alt=\"\(alt)\"></figure>")
            } else if mimeType.hasPrefix("video/") {
                let dimensionAttrs = videoDimensionAttributes(for: file.properties)
                chunks.append("<video src=\"\(FeedDialectText.escaped(sourceURL))\"\(dimensionAttrs)></video>")
            } else if mimeType.hasPrefix("audio/") {
                chunks.append("<audio src=\"\(FeedDialectText.escaped(sourceURL))\"></audio>")
            }
        }
        return chunks.joined()
    }

    private static func videoDimensionAttributes(for properties: MisskeyFileProperties?) -> String {
        guard let width = properties?.width, let height = properties?.height,
              width > 0, height > 0 else {
            return ""
        }
        return " width=\"\(Int(width))\" height=\"\(Int(height))\""
    }

    private static func nonEmptyURL(_ rawURL: String?) -> String? {
        guard let trimmed = rawURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") else {
            return nil
        }
        return trimmed
    }
}
