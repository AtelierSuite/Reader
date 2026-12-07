import EnhancedNavigation
import SwiftUI
import Hanami

struct AnalyticsPageView: View {

    @Environment(FeedManager.self) private var feedManager
    @Environment(BrowserTabStore.self) private var store
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var analytics: ReadingAnalytics?
    @State private var hasLoaded = false

    var body: some View {
        Group {
            if !hasLoaded {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let analytics, !analytics.isEmpty {
                ScrollView {
                    analyticsContent(analytics)
                        .padding(.horizontal)
                        .padding(.vertical, 16)
                }
            } else {
                ContentUnavailableView {
                    Label(
                        String(localized: "Empty.Title", table: "Analytics"),
                        systemImage: "chart.bar.xaxis"
                    )
                } description: {
                    Text(String(localized: "Empty.Description", table: "Analytics"))
                }
            }
        }
        .navigationTitle(String(localized: "Location.Analytics", table: "Browser"))
        .toolbarTitleDisplayMode(.inline)
        .sakuraBackground()
        .task(id: feedManager.dataAndRecentsRevision) {
            await loadAnalytics()
        }
    }

    @ViewBuilder
    private func analyticsContent(_ data: ReadingAnalytics) -> some View {
        VStack(spacing: 16) {
            AnalyticsOverviewGrid(analytics: data)

            if horizontalSizeClass == .regular {
                HStack(alignment: .top, spacing: 16) {
                    VStack(spacing: 16) {
                        AnalyticsActivityChartCard(analytics: data)
                        AnalyticsFeedsCard(analytics: data) { feedID in
                            store.navigate(to: .feed(feedID))
                        }
                        if !data.topAuthors.isEmpty {
                            AnalyticsAuthorsCard(authors: data.topAuthors)
                        }
                    }
                    .frame(maxWidth: .infinity)

                    VStack(spacing: 16) {
                        AnalyticsFunMilestonesCard(analytics: data)
                        if data.totalHourlySamples > 0 || data.busiestWeekday != nil {
                            AnalyticsRhythmCard(analytics: data)
                        }
                        if !data.sectionBreakdown.isEmpty {
                            AnalyticsContentMixCard(sections: data.sectionBreakdown)
                        }
                        AnalyticsLibrarySummaryCard(analytics: data)
                    }
                    .frame(maxWidth: .infinity)
                }
            } else {
                AnalyticsActivityChartCard(analytics: data)
                AnalyticsFunMilestonesCard(analytics: data)
                if data.totalHourlySamples > 0 || data.busiestWeekday != nil {
                    AnalyticsRhythmCard(analytics: data)
                }
                AnalyticsFeedsCard(analytics: data) { feedID in
                    store.navigate(to: .feed(feedID))
                }
                if !data.sectionBreakdown.isEmpty {
                    AnalyticsContentMixCard(sections: data.sectionBreakdown)
                }
                if !data.topAuthors.isEmpty {
                    AnalyticsAuthorsCard(authors: data.topAuthors)
                }
                AnalyticsLibrarySummaryCard(analytics: data)
            }
        }
        .frame(maxWidth: 1080)
        .frame(maxWidth: .infinity)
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
