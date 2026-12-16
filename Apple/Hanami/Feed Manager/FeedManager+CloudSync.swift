import Foundation

public extension FeedManager {

    func connectCloudSync() {
        let engine = CloudSyncEngine.shared
        engine.onRemoteChangesApplied = { [weak self] insertedNewFeeds in
            Task { @MainActor [weak self] in
                guard let self else { return }
                await withBackgroundActivity(reason: "Apply iCloud sync changes") {
                    await self.handleRemoteSyncChanges(insertedNewFeeds: insertedNewFeeds)
                }
            }
        }
        engine.onRemoteFeedDeleted = { [weak self] feed in
            Task { @MainActor [weak self] in
                guard let self else { return }
                await withBackgroundActivity(reason: "Apply iCloud feed deletion") {
                    await self.applyRemoteFeedDeletion(feed)
                }
            }
        }
        engine.startIfEnabled()
    }

    /// Stamps a user-driven edit so it wins sync conflicts, and queues the
    /// feed for upload. Reads the sync ID from the database because in-memory
    /// `Feed` values can predate the engine's backfill.
    func captureUserFeedEdit(feedID: Int64, change: () throws -> Void = {}) {
        do {
            try database.writeBatch {
                try change()
                try database.setFeedUserModifiedAt(feedID: feedID, date: Date())
            }
        } catch {
            log("CloudSyncEngine", "Failed to persist feed edit: \(error)")
            return
        }
        let syncID = (try? database.feed(byID: feedID))?.syncID
        CloudSyncEngine.shared.noteFeedChanged(syncID: syncID)
    }

    /// Records the deletion for sync. Call after the local row is gone.
    func captureUserFeedDeletion(syncID: String?) {
        guard let syncID else { return }
        CloudSyncEngine.shared.noteFeedDeleted(syncID: syncID)
    }

    func captureUserListEdit(listID: Int64, change: () throws -> Void = {}) {
        do {
            try database.writeBatch {
                try change()
                try database.setListUserModifiedAt(listID: listID, date: Date())
            }
        } catch {
            log("CloudSyncEngine", "Failed to persist list edit: \(error)")
            return
        }
        CloudSyncEngine.shared.noteListChanged(syncID: database.listSyncID(forListID: listID))
    }

    /// Records the deletion for sync. Call after the local row is gone.
    func captureUserListDeletion(syncID: String?) {
        guard let syncID else { return }
        CloudSyncEngine.shared.noteListDeleted(syncID: syncID)
    }

    private nonisolated static var remoteFeedRefreshConcurrency: Int { 4 }

    /// Writes a per-feed setting kept in UserDefaults and syncs the feed when it changed.
    func setFeedSetting(_ value: Any?, forKey key: String, feedID: Int64) {
        let defaults = UserDefaults.standard
        let storedValue = defaults.object(forKey: key)
        if let value {
            guard (storedValue as? NSObject)?.isEqual(value) != true else { return }
            defaults.set(value, forKey: key)
        } else {
            guard storedValue != nil else { return }
            defaults.removeObject(forKey: key)
        }
        captureUserFeedEdit(feedID: feedID)
    }

    /// Page style keys are a feed ID for feed pages, which sync with the feed.
    func setDisplayStyle(_ rawValue: String?, forPageKey pageKey: String) {
        let key = "Display.Style.\(pageKey)"
        if let feedID = Int64(pageKey) {
            setFeedSetting(rawValue, forKey: key, feedID: feedID)
        } else if let rawValue {
            UserDefaults.standard.set(rawValue, forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    private func handleRemoteSyncChanges(insertedNewFeeds: Bool) async {
        contentOverrideCache.removeAll()
        await loadFromDatabaseInBackground()
        guard insertedNewFeeds else { return }
        let newFeeds = feeds.filter { $0.lastFetched == nil }
        for feed in newFeeds where feed.acronymIcon == nil && feed.customIconURL == nil {
            generateAcronymIcon(feedID: feed.id, title: feed.title)
        }
        guard !newFeeds.isEmpty else { return }
        notifyIconChange()
        Task { [weak self] in
            guard let self else { return }
            await withBackgroundActivity(reason: "Refresh synced feed icons") {
                await self.refreshIcons(for: newFeeds)
            }
        }
        Task { [weak self] in
            guard let self else { return }
            await withBackgroundActivity(reason: "Refresh synced feeds") {
                await withTaskGroup(of: Void.self) { group in
                    var remaining = newFeeds.makeIterator()
                    var running = 0
                    while let feed = remaining.next() {
                        if running == Self.remoteFeedRefreshConcurrency {
                            await group.next()
                            running -= 1
                        }
                        group.addTask {
                            try? await self.refreshFeed(feed, reloadData: false)
                        }
                        running += 1
                    }
                }
                await self.loadFromDatabaseInBackground(animated: true)
            }
        }
    }

    /// Mirrors `deleteFeed(_:)` minus the tombstone: the deletion originated
    /// remotely, so queueing it again would echo it back to CloudKit.
    private func applyRemoteFeedDeletion(_ feed: Feed) async {
        let articleIDs = (try? database.articleIDs(forFeedID: feed.id)) ?? []
        try? database.deleteFeed(id: feed.id)
        PodcastDownloadManager.cleanupOrphanedDownloads()
        SpotlightIndexer.removeArticles(feedID: feed.id, articleIDs: articleIDs)
        await loadFromDatabaseInBackground()
    }
}
