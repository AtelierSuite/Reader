import AppIntents
import Foundation
import Hanami

struct ArticleEntity: AppEntity, Identifiable, Sendable {

    static let typeDisplayRepresentation: TypeDisplayRepresentation =
        TypeDisplayRepresentation(name: LocalizedStringResource("Article", table: "AppIntents"))
    static let defaultQuery = ArticleQuery()

    let id: String
    let articleID: Int64
    let title: String
    let author: String?
    let summary: String?
    let url: URL?
    let publishedDate: Date?
    let isRead: Bool
    let isBookmarked: Bool
    let feedTitle: String?
    let indexedTitle: String
    let indexedDescription: String?

    init(article: Article, feedTitle: String?) {
        self.id = String(article.id)
        self.articleID = article.id
        self.title = article.title
        self.author = article.author
        self.summary = article.summary.map { ContentBlock.stripMarkdown($0) }
        self.url = URL(string: article.url)
        self.publishedDate = article.publishedDate
        self.isRead = article.isRead
        self.isBookmarked = article.isBookmarked
        self.feedTitle = feedTitle
        self.indexedTitle = article.displayTitle
        self.indexedDescription = article.summary
            .flatMap { SpotlightIndexer.plainText(fromMarkup: $0) }
            .map { String($0.prefix(300)) }
    }

    var displayRepresentation: DisplayRepresentation {
        if let feedTitle, !feedTitle.isEmpty {
            DisplayRepresentation(title: "\(title)", subtitle: "\(feedTitle)")
        } else {
            DisplayRepresentation(title: "\(title)")
        }
    }

    @ComputedProperty(title: LocalizedStringResource("Article.Property.Title", table: "AppIntents"))
    var headline: String { title }

    @ComputedProperty(title: LocalizedStringResource("Article.Property.Feed", table: "AppIntents"))
    var source: String? { feedTitle }

    @ComputedProperty(title: LocalizedStringResource("Article.Property.Author", table: "AppIntents"))
    var byline: String? { author }

    @ComputedProperty(title: LocalizedStringResource("Article.Property.Summary", table: "AppIntents"))
    var excerpt: String? { summary }

    @ComputedProperty(title: LocalizedStringResource("Article.Property.Published", table: "AppIntents"))
    var published: Date? { publishedDate }

    @ComputedProperty(title: LocalizedStringResource("Article.Property.Link", table: "AppIntents"))
    var link: URL? { url }

    @ComputedProperty(title: LocalizedStringResource("Article.Property.Read", table: "AppIntents"))
    var hasBeenRead: Bool { isRead }

    @ComputedProperty(title: LocalizedStringResource("Article.Property.Bookmarked", table: "AppIntents"))
    var bookmarked: Bool { isBookmarked }

    @DeferredProperty(title: LocalizedStringResource("Article.Property.Text", table: "AppIntents"))
    var text: String {
        get async throws {
            await ArticleEntity.fullText(forArticleID: articleID, timeout: .seconds(10)) ?? summary ?? ""
        }
    }
}
