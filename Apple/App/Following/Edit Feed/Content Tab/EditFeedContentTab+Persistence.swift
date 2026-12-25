import Foundation
import Hanami

extension EditFeedContentTab {

    func initializeStateIfNeeded() async {
        guard !hasInitialized else { return }
        let database = feedManager.database
        let identifier = feedID
        guard let stored = await DatabaseManager.retryRead({
            try database.contentOverride(forFeedID: identifier)
        }), !Task.isCancelled else { return }
        hasInitialized = true

        let openModeRaw = UserDefaults.standard.string(forKey: "openMode-\(feedID)")
        openMode = openModeRaw.flatMap(FeedOpenMode.init(rawValue:)) ?? .inAppViewer
        let articleSourceRaw = UserDefaults.standard.string(forKey: "articleSource-\(feedID)")
        articleSource = articleSourceRaw.flatMap(ArticleSource.init(rawValue:)) ?? .automatic

        hidesPrereleases = UserDefaults.standard.bool(forKey: GitHubReleases.hidesPrereleasesKey(forFeedID: feedID))
        hidesWatched = UserDefaults.standard.bool(forKey: LetterboxdDialect.hidesWatchedKey(forFeedID: feedID))

        if let stored {
            overridesEnabled = stored.enabled
            titleField = stored.titleField
            bodyField = stored.bodyField
            authorField = stored.authorField
        }
        lastOverride = pendingOverride
    }

    func commitOverrideIfNeeded() {
        guard hasInitialized, pendingOverride != lastOverride else { return }
        lastOverride = pendingOverride
        if overridesEnabled {
            feedManager.setContentOverride(pendingOverride, forFeedID: feedID)
        } else {
            feedManager.setContentOverride(nil, forFeedID: feedID)
        }
    }
}
