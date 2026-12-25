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
        to article: ParsedArticle
    ) -> ParsedArticle {
        var enriched = article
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

        let existingContent = enriched.content ?? ""
        let publicMediaHTML = mediaHTML(for: publicFiles, skippingURLsPresentIn: existingContent)
        let sensitiveMediaHTML = mediaHTML(for: sensitiveFiles, skippingURLsPresentIn: existingContent)

        var combinedContent = existingContent
        if !publicMediaHTML.isEmpty {
            combinedContent += publicMediaHTML
        }
        if !sensitiveMediaHTML.isEmpty {
            combinedContent += "<details class=\"sakura-spoiler\"><summary>\(FeedDialectText.escaped(sensitiveLabel))</summary>\(sensitiveMediaHTML)</details>"
        }

        if let warning = detail.cw?.trimmingCharacters(in: .whitespacesAndNewlines),
           !warning.isEmpty,
           !combinedContent.contains("class=\"sakura-spoiler\"") {
            let label = "CW: \(MisskeyDialect.withoutCustomEmoji(warning))"
            enriched.title = String(label.prefix(FeedDialectText.postTitleLength))
            enriched.summary = "{{SPOILER}}\(ArticleMarker.escape(label)){{/SPOILER}}"
            combinedContent = "<details class=\"sakura-spoiler\"><summary>\(FeedDialectText.escaped(label))</summary>\(combinedContent)</details>"
        } else if !sensitiveFiles.isEmpty, enriched.summary?.contains("{{SPOILER}}") != true {
            enriched.summary = "{{SPOILER}}\(ArticleMarker.escape(sensitiveLabel)){{/SPOILER}}"
        }

        enriched.content = combinedContent.isEmpty ? nil : combinedContent

        let rawText = (detail.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedText = MisskeyDialect.withoutCustomEmoji(rawText)
        if cleanedText.isEmpty, (detail.cw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let authorLabel = emptyPostAuthorLabel(detail: detail, article: enriched)
            enriched.title = MisskeyDialect.emptyTextPostTitle(author: authorLabel)
        }

        return enriched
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
