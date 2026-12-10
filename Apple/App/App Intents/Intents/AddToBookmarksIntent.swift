import AppIntents
import Foundation
import Hanami

struct AddToBookmarksIntent: AppIntent {

    static let title: LocalizedStringResource =
        LocalizedStringResource("AddToBookmarks.Title", table: "AppIntents")

    static let description: IntentDescription = IntentDescription(
        LocalizedStringResource("AddToBookmarks.Description", table: "AppIntents")
    )

    @Parameter(
        title: LocalizedStringResource("AddToBookmarks.Parameter.Article", table: "AppIntents")
    )
    var article: ArticleEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$article) to bookmarks")
    }

    func perform() async throws -> some IntentResult & ReturnsValue<Bool> {
        .result(value: await Self.bookmark(articleID: article.articleID))
    }

    @MainActor
    private static func bookmark(articleID: Int64) -> Bool {
        let database = DatabaseManager.shared
        guard let feedManager = OpenContent.feedManager else {
            return (try? database.setBookmarked(id: articleID, bookmarked: true)) ?? false
        }
        guard let stored = try? database.article(byID: articleID),
              !feedManager.isBookmarked(stored) else {
            return false
        }
        feedManager.toggleBookmark(stored)
        return true
    }
}
