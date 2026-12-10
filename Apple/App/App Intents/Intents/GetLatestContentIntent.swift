import AppIntents
import Foundation
import Hanami

struct GetLatestContentIntent: AppIntent {

    static let title: LocalizedStringResource =
        LocalizedStringResource("GetLatestContent.Title", table: "AppIntents")

    static let description: IntentDescription = IntentDescription(
        LocalizedStringResource("GetLatestContent.Description", table: "AppIntents")
    )

    @Parameter(
        title: LocalizedStringResource("GetLatestContent.Parameter.Feed", table: "AppIntents")
    )
    var feed: FeedEntity?

    @Parameter(
        title: LocalizedStringResource("GetLatestContent.Parameter.List", table: "AppIntents")
    )
    var list: ListEntity?

    @Parameter(
        title: LocalizedStringResource("GetLatestContent.Parameter.Topic", table: "AppIntents")
    )
    var topic: TopicPeopleEntity?

    private static let candidateCount = 50

    static var parameterSummary: some ParameterSummary {
        Summary("Get latest content") {
            \.$feed
            \.$list
            \.$topic
        }
    }

    func perform() async throws -> some IntentResult & ReturnsValue<ArticleEntity?> {
        let database = DatabaseManager.shared
        let article = await Task.detached { () -> Article? in
            if let feedID = self.feed?.feedID {
                let recent = (try? database.articles(forFeedID: feedID, limit: Self.candidateCount)) ?? []
                return IntentContentFilter.visible(recent, database: database, includeMutedFeeds: true).first
            }
            if let listID = self.list?.listID {
                let feedIDs = (try? database.feedIDs(forListID: listID)) ?? []
                guard !feedIDs.isEmpty else { return nil }
                let recent = (try? database.articles(forFeedIDs: feedIDs, limit: Self.candidateCount)) ?? []
                let visible = IntentContentFilter.visible(recent, database: database)
                return FeedManager.applyListRules(visible, listID: listID, database: database).first
            }
            if let topic = self.topic {
                let recent = (try? database.articlesForEntity(
                    name: topic.name,
                    types: topic.entityTypes,
                    limit: Self.candidateCount
                )) ?? []
                return IntentContentFilter.visible(recent, database: database).first
            }
            let recent = (try? database.allArticles(limit: Self.candidateCount)) ?? []
            return IntentContentFilter.visible(recent, database: database).first
        }.value

        guard let article else {
            return .result(value: nil)
        }
        let feedTitle = try? database.feed(byID: article.feedID)?.title
        return .result(value: ArticleEntity(article: article, feedTitle: feedTitle))
    }
}
