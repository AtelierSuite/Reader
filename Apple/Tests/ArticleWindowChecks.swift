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
        var tracker = ArticleVisibilityTracker()
        tracker.capture(from: [article], isEnabled: true, isRead: { _ in false })
        precondition(tracker.keepingShownEntries(of: [entries[0]], in: []) == [entries[0]])
        tracker.updateAfterReload(isEmpty: true, articles: [], isEnabled: true, isRead: { $0.isRead })
        precondition(tracker.visibleIDs == nil)
        let incoming = Article(id: 5, feedID: 2, title: "New", url: "https://example.org/new", isRead: false)
        tracker.updateAfterReload(isEmpty: false, articles: [incoming], isEnabled: true, isRead: { $0.isRead })
        precondition(tracker.filter([incoming], isEnabled: true).first?.id == incoming.id)
        print("Article window checks passed")
    }
}
