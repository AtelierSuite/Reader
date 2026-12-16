import Foundation
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

public extension FeedManager {

    // MARK: - Feed CRUD

    func addFeed(url: String, title: String, siteURL: String,
                 description: String = "", iconURL: String? = nil,
                 category: String? = nil, isPodcast: Bool = false) throws {
        guard !database.feedExists(url: url) else {
            throw FeedError.alreadyExists
        }
        let newHost = URL(string: siteURL)?.host
            ?? URL(string: url)?.host
            ?? ""
        if let key = FollowLimitSetDomains.limitKey(for: newHost),
           let limit = FollowLimitSetDomains.limits[key] {
            let current = feeds.filter { existing in
                FollowLimitSetDomains.limitKey(for: existing.domain) == key
            }.count
            if current >= limit {
                throw FeedError.followLimitExceeded(host: key, limit: limit)
            }
        }
        let feedID = try database.insertFeed(
            title: title, url: url, siteURL: siteURL,
            description: description, iconURL: iconURL,
            category: category, isPodcast: isPodcast
        )
        generateAcronymIcon(feedID: feedID, title: title)
        let newFeed = try? database.feed(byID: feedID)
        CloudSyncEngine.shared.noteFeedChanged(syncID: newFeed?.syncID)
        Task { await loadFromDatabaseInBackground() }
        if let newFeed {
            Task {
                try? await refreshFeed(newFeed)
                reloadWidgetTimelines()
            }
        }
    }

    func deleteFeed(_ feed: Feed) throws {
        let syncID = (try? database.feed(byID: feed.id))?.syncID ?? feed.syncID
        let articleIDs = (try? database.articleIDs(forFeedID: feed.id)) ?? []
        let containingListIDs = (try? database.listIDs(forFeedID: feed.id)) ?? []
        try database.deleteFeed(id: feed.id, recordDeletion: true)
        captureUserFeedDeletion(syncID: syncID)
        Task { await NewContentNotifier.shared.removeDeliveredNotifications(forFeedID: feed.id) }
        containingListIDs.forEach { captureUserListEdit(listID: $0) }
        PodcastDownloadManager.cleanupOrphanedDownloads()
        SpotlightIndexer.removeArticles(feedID: feed.id, articleIDs: articleIDs)
        Task { await loadFromDatabaseInBackground() }
        reloadWidgetTimelines()
    }

    func toggleMuted(_ feed: Feed) {
        captureUserFeedEdit(feedID: feed.id) {
            try database.updateFeedMuted(id: feed.id, isMuted: !feed.isMuted)
        }
        Task { await loadFromDatabaseInBackground() }
        reloadWidgetTimelines()
        if feed.notifiesNewContent {
            NewContentNotifications.postDidChange()
        }
    }

    /// Installs the fetched title on the first refresh after add, and the
    /// profile photo whenever one is passed in.
    func applyFetcherMetadataRefresh(
        feed: Feed,
        fetchdTitle: String,
        profileImage: PlatformImage?
    ) async {
        let isFirstFetch = feed.lastFetched == nil
        guard isFirstFetch || profileImage != nil else { return }
        let effectiveTitle = feed.isTitleCustomized || !isFirstFetch ? feed.title : fetchdTitle
        let shouldInstallProfilePhoto = profileImage != nil
            && (feed.customIconURL == nil || feed.customIconURL == "photo")
        let database = database
        if shouldInstallProfilePhoto, let image = profileImage {
            await Iconography.shared.setCustomIcon(image, feedID: feed.id)
            try? await Task.detached {
                try database.updateFeedDetails(
                    id: feed.id, title: effectiveTitle, url: feed.url,
                    customIconURL: "photo",
                    isTitleCustomized: feed.isTitleCustomized
                )
            }.value
            await MainActor.run { self.notifyIconChange() }
        } else if feed.title != effectiveTitle {
            try? await Task.detached {
                try database.updateFeedDetails(
                    id: feed.id, title: effectiveTitle, url: feed.url,
                    customIconURL: feed.customIconURL,
                    isTitleCustomized: feed.isTitleCustomized
                )
            }.value
        }
    }

    func updateFeedDetails(_ feed: Feed, title: String, url: String,
                           customIconURL: String?) {
        let titleIsCustomized = feed.isTitleCustomized || title != feed.title
        captureUserFeedEdit(feedID: feed.id) {
            try database.updateFeedDetails(id: feed.id, title: title, url: url,
                                            customIconURL: customIconURL,
                                            isTitleCustomized: titleIsCustomized)
        }
        if title != feed.title {
            generateAcronymIcon(feedID: feed.id, title: title)
        }
        Task { await loadFromDatabaseInBackground() }
        notifyIconChange()
    }

    func updateFeedDescription(_ feed: Feed, description: String) {
        guard description != feed.feedDescription else { return }
        captureUserFeedEdit(feedID: feed.id) {
            try database.updateFeedDescription(id: feed.id, description: description)
        }
        Task { await loadFromDatabaseInBackground() }
    }

}
