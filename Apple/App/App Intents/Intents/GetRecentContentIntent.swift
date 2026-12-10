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
        title: LocalizedStringResource("GetRecentContent.Parameter.Since", table: "AppIntents"),
        description: LocalizedStringResource("GetRecentContent.Parameter.Since.Description", table: "AppIntents")
    )
    var since: Date?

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

    private static let candidateLimit = 1000
    private static let maximumLookback: TimeInterval = 31 * 24 * 3600

    static var parameterSummary: some ParameterSummary {
        When(\.$since, .hasAnyValue) {
            Summary("Get content since \(\.$since)") {
                \.$keyword
                \.$feed
                \.$unreadOnly
                \.$limit
            }
        } otherwise: {
            Summary("Get content from the last \(\.$hours) hours") {
                \.$since
                \.$keyword
                \.$feed
                \.$unreadOnly
                \.$limit
            }
        }
    }

    func perform() async throws -> some IntentResult & ReturnsValue<[ArticleEntity]> {
        let database = DatabaseManager.shared
        let earliest = Date.now.addingTimeInterval(-Self.maximumLookback)
        let start = since.map { max($0, earliest) }
            ?? Date.now.addingTimeInterval(-Double(hours) * 3600)
        let feedID = feed?.feedID
        let trimmedKeyword = keyword?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let onlyUnread = unreadOnly
        let cap = limit
        let entities = await Task.detached { () -> [ArticleEntity] in
            let candidates = (try? database.recentArticles(
                since: start,
                feedID: feedID,
                unreadOnly: onlyUnread,
                limit: Self.candidateLimit
            )) ?? []
            let visible = IntentContentFilter.visible(
                candidates, database: database, includeMutedFeeds: feedID != nil
            )
            let matches = visible.filter { article in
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
