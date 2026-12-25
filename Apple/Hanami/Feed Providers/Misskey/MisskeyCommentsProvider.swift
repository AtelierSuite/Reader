import Foundation

public nonisolated enum MisskeyCommentsProvider {

    static func noteID(from url: URL) -> String? {
        let components = url.pathComponents
        guard components.count == 3, components[1] == "notes",
              components[2].allSatisfy({ $0.isLetter || $0.isNumber }) else { return nil }
        return components[2]
    }

    struct Note: Decodable {
        let id: String
        let text: String?
        let cw: String?
        let createdAt: String?
        let emojis: [String: String]?
        let user: User?
    }

    struct User: Decodable {
        let name: String?
        let username: String?
        let host: String?
        let emojis: [String: String]?
    }
}

extension MisskeyCommentsProvider: FeedProvider {

    public nonisolated static var providerID: String { "misskey" }

    public nonisolated static var domains: Set<String> { [] }

    public nonisolated static func matchesFeedURL(_ feedURL: String) -> Bool { false }
}

extension MisskeyCommentsProvider: CommentsProvider {

    public nonisolated static func canProvideComments(for article: Article, in feed: Feed?) -> Bool {
        commentsURL(for: article, in: feed) != nil
    }

    public nonisolated static func commentsURL(for article: Article, in feed: Feed?) -> URL? {
        guard let feed, feed.isFediverseFeed, let url = URL(string: article.url), noteID(from: url) != nil else {
            return nil
        }
        return url
    }

    public static func fetchComments(
        for article: Article, in feed: Feed?, limit: Int
    ) async throws -> [FetchedComment] {
        guard limit > 0, let noteURL = commentsURL(for: article, in: feed), let host = noteURL.host,
              let noteID = noteID(from: noteURL),
              let apiURL = URL(string: "https://\(host)/api/notes/replies") else { return [] }
        var request = URLRequest.sakura(url: apiURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["noteId": noteID, "limit": limit])
        guard let replies = try await JSONCommentsFetching.decode(
            [Note].self, from: request, source: "Misskey"
        ) else { return [] }
        let serverEmojis = await MisskeyEmojiStore.shared.emojis(forHost: host)
        return replies.prefix(limit).compactMap { reply in
            let emojis = MisskeyEmojiStore.mergedEmojis(
                server: serverEmojis,
                note: reply.emojis,
                user: reply.user?.emojis
            )
            let rawText = reply.cw.map { "CW: \($0)" } ?? reply.text ?? ""
            let text = MisskeyEmojiStore.resolveInlineMarkup(rawText, emojis: emojis)
            guard !text.isEmpty else { return nil }
            let name = MisskeyEmojiStore.resolveInlineMarkup(reply.user?.name ?? "", emojis: emojis)
            return FetchedComment(
                author: name.isEmpty ? "@\(reply.user?.username ?? "")" : name,
                body: text,
                createdDate: JSONCommentsFetching.date(reply.createdAt),
                sourceURL: "https://\(host)/notes/\(reply.id)"
            )
        }
    }
}
