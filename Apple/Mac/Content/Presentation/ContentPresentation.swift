import Foundation
import Hanami

/// The Browsing settings applied to a page's content, as iOS applies them:
/// Hide Read Content keeps only what was unread when the page opened, plus
/// what arrives while it's open, and older content is revealed a batch at a
/// time as the list scrolls.
struct ContentPresentation {

    private var shownIDs: Set<Int64>?
    private var loadedCount = 0
    private(set) var settings = Settings(hidesViewedContent: false)

    struct Settings: Equatable {
        let hidesViewedContent: Bool
        var markAllReadRevision = 0

        @MainActor
        static func current(for location: BrowserLocation, in feedManager: FeedManager) -> Settings {
            guard let pageKey = location.pageKey(in: feedManager),
                  feedManager.hidesReadContent(onPage: pageKey) else {
                return Settings(hidesViewedContent: false)
            }
            return Settings(
                hidesViewedContent: true,
                markAllReadRevision: feedManager.markAllReadRevisions[pageKey, default: 0]
            )
        }
    }

    /// Starts over for a page that has just been opened.
    mutating func begin(with articles: [Article], isRead: (Article) -> Bool, settings: Settings) {
        self.settings = settings
        shownIDs = settings.hidesViewedContent ? Set(articles.filter { !isRead($0) }.map(\.id)) : nil
        loadedCount = InfiniteScroll.batchSize
    }

    /// Content that arrives while the page is open is shown, read or not later.
    mutating func absorb(_ articles: [Article], isRead: (Article) -> Bool, settings: Settings) {
        guard self.settings == settings else {
            begin(with: articles, isRead: isRead, settings: settings)
            return
        }
        guard shownIDs != nil else { return }
        shownIDs?.formUnion(articles.filter { !isRead($0) }.map(\.id))
    }

    func present(_ articles: [Article]) -> [Article] {
        Array(visibleArticles(of: articles).prefix(loadedCount))
    }

    func canLoadMore(_ articles: [Article]) -> Bool {
        visibleArticles(of: articles).count > loadedCount
    }

    mutating func loadMore(of articles: [Article]) {
        let visibleCount = visibleArticles(of: articles).count
        guard visibleCount > loadedCount else { return }
        loadedCount = min(loadedCount + InfiniteScroll.batchSize, visibleCount)
    }

    private func visibleArticles(of articles: [Article]) -> [Article] {
        shownIDs.map { shown in articles.filter { shown.contains($0.id) } } ?? articles
    }
}
