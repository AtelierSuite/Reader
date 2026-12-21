import Hanami

@main
struct ArticleWindowChecks {
    static func main() {
        let article = Article(id: 1, feedID: 2, title: "Test", url: "https://example.org", isRead: true)
        let entries = (1...InfiniteScroll.batchSize + 1).map { ArticleIDEntry(id: Int64($0), publishedDate: nil) }
        var window = ArticleWindow()
        let initial = window.beginReplacement(with: entries, resetting: true)
        window.apply(initial, articles: [article])
        let failed = window.beginReplacement(with: [], resetting: true)
        precondition(window.apply(failed, articles: nil) == nil)
        precondition(window.entries == entries && window.articles.first?.id == article.id && window.hasMore)
        let empty = window.beginReplacement(with: [], resetting: true)
        precondition(window.apply(empty, articles: [])?.isEmpty == true)
        precondition(window.entries.isEmpty && window.articles.isEmpty && !window.hasMore)
        print("Article window checks passed")
    }
}
