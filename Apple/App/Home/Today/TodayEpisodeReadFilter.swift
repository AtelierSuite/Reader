import SwiftUI
import Hanami

/// Follows read state in its own body so mark-read changes only invalidate
/// TodayView when the visible episodes actually change.
struct TodayEpisodeReadFilter: View {

    @Environment(FeedManager.self) private var feedManager
    @Environment(TodayManager.self) private var todayManager
    @Binding var visibleEpisodes: TodayVisibleEpisodes

    var body: some View {
        let filteredEpisodes = TodayVisibleEpisodes(
            podcasts: todayManager.unreadPodcastEpisodes.filter { !feedManager.isRead($0) },
            videos: todayManager.unreadVideoEpisodes.filter { !feedManager.isRead($0) }
        )
        Color.clear
            .onChange(of: filteredEpisodes, initial: true) { _, newEpisodes in
                visibleEpisodes = newEpisodes
            }
    }
}
