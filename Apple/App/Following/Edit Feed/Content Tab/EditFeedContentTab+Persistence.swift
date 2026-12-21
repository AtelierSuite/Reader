import Foundation
import Hanami

extension EditFeedContentTab {

    func initializeStateIfNeeded() {
        guard !hasInitialized else { return }
        let stored: ContentOverride?
        do {
            stored = try feedManager.database.contentOverride(forFeedID: feedID)
        } catch {
            return
        }
        hasInitialized = true

        let openModeRaw = UserDefaults.standard.string(forKey: "openMode-\(feedID)")
        openMode = openModeRaw.flatMap(FeedOpenMode.init(rawValue:)) ?? .inAppViewer
        let articleSourceRaw = UserDefaults.standard.string(forKey: "articleSource-\(feedID)")
        articleSource = articleSourceRaw.flatMap(ArticleSource.init(rawValue:)) ?? .automatic

        hidesPrereleases = UserDefaults.standard.bool(forKey: GitHubReleases.hidesPrereleasesKey(forFeedID: feedID))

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
