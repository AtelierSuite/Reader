import SwiftUI
import Hanami

extension TodayView {

    // MARK: - Refresh

    var scopedRefreshState: ScopedRefreshState {
        feedManager.scopedRefreshes["section.today"] ?? ScopedRefreshState()
    }

    func startRefreshWithoutBlocking() {
        guard !scopedRefreshState.hasActiveProgress,
              !feedManager.hasActiveRefreshProgress else { return }
        feedManager.flushDebouncedReads()
        let feeds = feedManager.feeds
        let loadEntities = contentInsightsEnabled
        Task { @MainActor in
            await feedManager.refreshFeeds(scope: "section.today", feeds: feeds, runNLP: loadEntities)
            todayManager.load(
                feedManager: feedManager,
                dataRevision: feedManager.dataAndRecentsRevision,
                loadEntities: loadEntities
            )
        }
    }
}
