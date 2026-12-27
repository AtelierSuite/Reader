import Foundation

public extension FeedManager {

    /// Widgets read the database directly, so they must re-apply the rules the app filters with.
    /// Over-fetches and grows the window until enough articles survive filtering.
    nonisolated static func visibleArticles(
        limit: Int,
        fetch: (Int) throws -> [Article],
        filter: ([Article]) -> [Article]
    ) rethrows -> [Article] {
        guard limit > 0 else { return [] }
        var fetchLimit = limit
        while true {
            let raw = try fetch(fetchLimit)
            let visible = filter(raw)
            if visible.count >= limit || raw.count < fetchLimit || fetchLimit > Int.max / 2 || Task.isCancelled {
                return Array(visible.prefix(limit))
            }
            fetchLimit *= 2
        }
    }
}
