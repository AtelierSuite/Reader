import AppIntents
import Foundation
import Hanami

struct GetRecentContentIntent: AppIntent {

    static let title: LocalizedStringResource =
        LocalizedStringResource("GetRecentContent.Title", table: "AppIntents")

    static let description: IntentDescription = IntentDescription(
        LocalizedStringResource("GetRecentContent.Description", table: "AppIntents")
    )

    @Parameter(
        title: LocalizedStringResource("GetRecentContent.Parameter.Keyword", table: "AppIntents")
    )
    var keyword: String?

    @Parameter(
        title: LocalizedStringResource("GetRecentContent.Parameter.Feed", table: "AppIntents")
    )
    var feed: FeedEntity?

    @Parameter(
        title: LocalizedStringResource("GetRecentContent.Parameter.Hours", table: "AppIntents"),
        default: 24,
        inclusiveRange: (1, 168)
    )
    var hours: Int

    @Parameter(
        title: LocalizedStringResource("GetRecentContent.Parameter.UnreadOnly", table: "AppIntents"),
        default: false
    )
    var unreadOnly: Bool

    @Parameter(
        title: LocalizedStringResource("GetRecentContent.Parameter.Limit", table: "AppIntents"),
        default: 25,
        inclusiveRange: (1, 100)
    )
    var limit: Int

    static var parameterSummary: some ParameterSummary {
        Summary("Get content from the last \(\.$hours) hours") {
            \.$keyword
            \.$feed
            \.$unreadOnly
            \.$limit
        }
    }

    func perform() async throws -> some IntentResult & ReturnsValue<[ArticleEntity]> {
        let database = DatabaseManager.shared
        let since = Date.now.addingTimeInterval(-Double(hours) * 3600)
        let feedID = feed?.feedID
        let trimmedKeyword = keyword?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let onlyUnread = unreadOnly
        let cap = limit
        let entities = await Task.detached { () -> [ArticleEntity] in
            let candidates: [Article]
            if let feedID {
                candidates = (try? database.articles(forFeedID: feedID, since: since)) ?? []
            } else {
                candidates = (try? database.allArticles(since: since, limit: nil)) ?? []
            }
            let visible = IntentContentFilter.visible(
                candidates, database: database, includeMutedFeeds: feedID != nil
            )
            let matches = visible.filter { article in
                if onlyUnread && article.isRead { return false }
                guard !trimmedKeyword.isEmpty else { return true }
                return article.title.localizedStandardContains(trimmedKeyword)
                    || (article.summary?.localizedStandardContains(trimmedKeyword) ?? false)
            }
            let feeds = (try? database.allFeeds()) ?? []
            let titlesByID = Dictionary(uniqueKeysWithValues: feeds.map { ($0.id, $0.title) })
            return matches.prefix(cap).map { article in
                ArticleEntity(article: article, feedTitle: titlesByID[article.feedID])
            }
        }.value
        return .result(value: entities)
    }
}
