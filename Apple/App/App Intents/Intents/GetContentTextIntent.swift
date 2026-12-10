import AppIntents
import Foundation
import Hanami

struct GetContentTextIntent: AppIntent {

    static let title: LocalizedStringResource =
        LocalizedStringResource("GetContentText.Title", table: "AppIntents")

    static let description: IntentDescription = IntentDescription(
        LocalizedStringResource("GetContentText.Description", table: "AppIntents")
    )

    @Parameter(
        title: LocalizedStringResource("GetContentText.Parameter.Article", table: "AppIntents")
    )
    var article: ArticleEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Get text of \(\.$article)")
    }

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        .result(value: await ArticleEntity.fullText(forArticleID: article.articleID) ?? "")
    }
}
