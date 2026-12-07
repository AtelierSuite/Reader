import Hanami
import SwiftUI

struct AnalyticsPage: View {

    let feedManager: FeedManager
    let actions: TodayActions
    let revisions: WindowDataRevisions

    @State private var analytics: ReadingAnalytics?
    @State private var hasLoaded = false

    var body: some View {
        Group {
            if !hasLoaded {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let analytics, !analytics.isEmpty {
                ScrollView {
                    VStack(spacing: 16) {
                        AnalyticsMacOverviewGrid(analytics: analytics)

                        HStack(alignment: .top, spacing: 16) {
                            VStack(spacing: 16) {
                                AnalyticsMacActivityCard(analytics: analytics)
                                AnalyticsMacFeedsCard(analytics: analytics) { feedID in
                                    actions.open(.feed(feedID))
                                }
                                if !analytics.topAuthors.isEmpty {
                                    AnalyticsMacAuthorsCard(authors: analytics.topAuthors)
                                }
                            }
                            .frame(maxWidth: .infinity)

                            VStack(spacing: 16) {
                                AnalyticsMacMilestonesCard(analytics: analytics)
                                if analytics.totalHourlySamples > 0 || analytics.busiestWeekday != nil {
                                    AnalyticsMacRhythmCard(analytics: analytics)
                                }
                                if !analytics.sectionBreakdown.isEmpty {
                                    AnalyticsMacContentMixCard(sections: analytics.sectionBreakdown)
                                }
                                AnalyticsMacLibrarySummaryCard(analytics: analytics)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(maxWidth: 1080)
                    .frame(maxWidth: .infinity)
                    .padding(16)
                }
            } else {
                ContentUnavailableView(
                    String(localized: "Empty.Title", table: "Analytics"),
                    systemImage: "chart.bar.xaxis",
                    description: Text(String(localized: "Empty.Description", table: "Analytics"))
                )
            }
        }
        .task(id: revisions.dataRevision) {
            await loadAnalytics()
        }
    }

    private func loadAnalytics() async {
        let database = DatabaseManager.shared
        let feeds = feedManager.feeds
        let listCount = feedManager.lists.count
        let loaded = await Task.detached(priority: .userInitiated) {
            try? database.readingAnalytics(feeds: feeds, listCount: listCount)
        }.value
        guard !Task.isCancelled else { return }
        analytics = loaded
        hasLoaded = true
    }
}
