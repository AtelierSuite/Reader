import Hanami

/// The loaded prefix of a page's preloaded IDs. Later batches fetch and append
/// only their own slice so scrolling deeper never re-reads earlier rows.
struct ArticleWindow {

    private(set) var entries: [ArticleIDEntry] = []
    private(set) var articles: [Article] = []
    private(set) var loadedCount = 0
    private(set) var hasLoaded = false

    var hasMore: Bool { loadedCount < entries.count }

    mutating func replaceEntries(
        _ newEntries: [ArticleIDEntry],
        resetting: Bool,
        fetch: ([Int64]) -> [Article]
    ) {
        entries = newEntries
        let target = resetting ? InfiniteScroll.batchSize : max(loadedCount, InfiniteScroll.batchSize)
        loadedCount = min(target, entries.count)
        articles = fetch(entries.prefix(loadedCount).map(\.id))
        hasLoaded = true
    }

    mutating func reset(fetch: ([Int64]) -> [Article]) {
        replaceEntries(entries, resetting: true, fetch: fetch)
    }

    mutating func loadNextBatch(fetch: ([Int64]) -> [Article]) -> [Article] {
        guard hasMore else { return [] }
        let end = min(loadedCount + InfiniteScroll.batchSize, entries.count)
        let batch = fetch(entries[loadedCount..<end].map(\.id))
        loadedCount = end
        articles += batch
        return batch
    }
}
