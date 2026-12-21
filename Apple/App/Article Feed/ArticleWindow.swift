import Hanami

/// The loaded prefix of a page's preloaded IDs. Later batches fetch and append
/// only their own slice so scrolling deeper never re-reads earlier rows.
/// Fetches happen off the main actor between `begin…` and `apply`; a newer
/// request makes older ones stale so their results are dropped.
struct ArticleWindow {

    struct Request {
        fileprivate let generation: Int
        fileprivate let entries: [ArticleIDEntry]
        fileprivate let loadedCount: Int
        fileprivate let isAppend: Bool
        let ids: [Int64]
    }

    private(set) var entries: [ArticleIDEntry] = []
    private(set) var articles: [Article] = []
    private(set) var loadedCount = 0
    private(set) var isLoadingMore = false
    private var generation = 0

    var hasMore: Bool { loadedCount < entries.count }

    mutating func beginReplacement(with newEntries: [ArticleIDEntry], resetting: Bool) -> Request {
        generation += 1
        isLoadingMore = false
        let target = resetting ? InfiniteScroll.batchSize : max(loadedCount, InfiniteScroll.batchSize)
        let count = min(target, newEntries.count)
        return Request(
            generation: generation,
            entries: newEntries,
            loadedCount: count,
            isAppend: false,
            ids: newEntries.prefix(count).map(\.id)
        )
    }

    mutating func beginNextBatch() -> Request? {
        guard hasMore, !isLoadingMore else { return nil }
        isLoadingMore = true
        let end = min(loadedCount + InfiniteScroll.batchSize, entries.count)
        return Request(
            generation: generation,
            entries: entries,
            loadedCount: end,
            isAppend: true,
            ids: entries[loadedCount..<end].map(\.id)
        )
    }

    /// Returns the articles this request added, or `nil` if it went stale.
    @discardableResult
    mutating func apply(_ request: Request, articles fetched: [Article]?) -> [Article]? {
        guard request.generation == generation else { return nil }
        guard let fetched, !Task.isCancelled else {
            if request.isAppend { isLoadingMore = false }
            return nil
        }
        if request.isAppend {
            articles += fetched
            isLoadingMore = false
        } else {
            entries = request.entries
            articles = fetched
        }
        loadedCount = request.loadedCount
        return fetched
    }
}
