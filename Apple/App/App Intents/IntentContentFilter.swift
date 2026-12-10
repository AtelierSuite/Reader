import Foundation
import Hanami

enum IntentContentFilter {

    nonisolated static func visible(
        _ articles: [Article],
        database: DatabaseManager,
        includeMutedFeeds: Bool = false
    ) -> [Article] {
        var candidates = articles
        if !includeMutedFeeds {
            let mutedFeedIDs = Set(((try? database.allFeeds()) ?? []).filter(\.isMuted).map(\.id))
            if !mutedFeedIDs.isEmpty {
                candidates = candidates.filter { !mutedFeedIDs.contains($0.feedID) }
            }
        }
        return FeedManager.applyAllRules(candidates, database: database)
    }
}
