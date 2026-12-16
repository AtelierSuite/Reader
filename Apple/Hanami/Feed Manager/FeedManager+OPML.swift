import Foundation

public extension FeedManager {

    // MARK: - OPML Export

    func exportOPML() -> String {
        OPMLManager.shared.generateOPML(from: feeds.filter { $0.isOPMLPortable })
    }

    // MARK: - OPML Import

    private func deleteAllFeedsBeforeImport() throws {
        let existing = try database.allFeeds()
        for feed in existing {
            let containingListIDs = (try? database.listIDs(forFeedID: feed.id)) ?? []
            let deletedIDs = try database.deleteFeed(id: feed.id, recordDeletion: true)
            for syncID in deletedIDs { captureUserFeedDeletion(syncID: syncID) }
            containingListIDs.forEach { captureUserListEdit(listID: $0) }
        }
    }

    func importOPML(data: Data, overwrite: Bool) throws -> Int {
        try importPortableFeeds(OPMLManager.shared.parseOPML(data: data), overwrite: overwrite)
    }

    func importGoogleTakeoutCSV(data: Data, overwrite: Bool) throws -> Int {
        try importPortableFeeds(GoogleTakeoutCSVParser.parseSubscriptions(data: data), overwrite: overwrite)
    }

    internal func importPortableFeeds(_ candidateFeeds: [OPMLFeed], overwrite: Bool) throws -> Int {
        let opmlFeeds = candidateFeeds
            .filter { Feed.isOPMLPortableURL($0.xmlURL) }
        guard !opmlFeeds.isEmpty else { return 0 }

        if overwrite {
            try deleteAllFeedsBeforeImport()
        }

        var inserted: [InsertedOPMLFeed] = []
        try database.writeBatch {
            for opmlFeed in opmlFeeds {
                if database.feedExists(url: opmlFeed.xmlURL) {
                    continue
                }
                let siteURL = opmlFeed.htmlURL.isEmpty
                    ? (FeedProviderRegistry.inferredSiteURL(forFeedURL: opmlFeed.xmlURL) ?? "")
                    : opmlFeed.htmlURL
                let feedID = try database.insertFeed(
                    title: opmlFeed.title,
                    url: opmlFeed.xmlURL,
                    siteURL: siteURL,
                    description: opmlFeed.description,
                    category: opmlFeed.category
                )
                inserted.append(InsertedOPMLFeed(
                    feedID: feedID,
                    url: opmlFeed.xmlURL,
                    siteURL: siteURL,
                    category: opmlFeed.category,
                    title: opmlFeed.title
                ))
            }
        }
        // Sync IDs are read back once the batch has been committed.
        for row in inserted {
            generateAcronymIcon(feedID: row.feedID, title: row.title)
            CloudSyncEngine.shared.noteFeedChanged(syncID: (try? database.feed(byID: row.feedID))?.syncID)
        }

        loadFromDatabase()

        if !inserted.isEmpty {
            Task { [inserted] in
                for row in inserted {
                    guard !row.siteURL.isEmpty else { continue }
                    await self.enrichInsertedFeed(
                        feedID: row.feedID,
                        url: row.url,
                        siteURL: row.siteURL,
                        category: row.category,
                        fallbackTitle: row.title
                    )
                }
                await self.loadFromDatabaseInBackground()
            }
        }

        return inserted.count
    }
}

private struct InsertedOPMLFeed: Sendable {
    let feedID: Int64
    let url: String
    let siteURL: String
    let category: String?
    let title: String
}
