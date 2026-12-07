import EnhancedNavigation
import SwiftUI
import Hanami

struct AnalyticsPageView: View {

    @Environment(FeedManager.self) private var feedManager
    @Environment(BrowserTabStore.self) private var store
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var selectedRange: AnalyticsTimeRange = .allTime
    @State private var analytics: ReadingAnalytics?
    @State private var hasLoaded = false
    @State private var isShowingRecapSheet = false

    var body: some View {
        Group {
            if !hasLoaded {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let analytics, !analytics.isEmpty {
                ScrollView {
                    analyticsContent(analytics)
                        .padding(16)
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
        .toolbar {
            if let analytics, !analytics.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isShowingRecapSheet = true
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel(String(localized: "Recap.ShareButton", table: "Analytics"))
                }
            }
        }
        .sheet(isPresented: $isShowingRecapSheet) {
            if let analytics {
                AnalyticsRecapShareSheet(analytics: analytics)
                    .presentationDetents([.large])
            }
        }
        .sakuraBackground()
        .task(id: "\(feedManager.dataAndRecentsRevision)|\(selectedRange.rawValue)") {
            await loadAnalytics()
        }
    }

    @ViewBuilder
    private func analyticsContent(_ data: ReadingAnalytics) -> some View {
        VStack(spacing: 16) {
            Picker(String(localized: "Range.Title", table: "Analytics"), selection: $selectedRange) {
                Text(String(localized: "Range.7D", table: "Analytics")).tag(AnalyticsTimeRange.last7Days)
                Text(String(localized: "Range.30D", table: "Analytics")).tag(AnalyticsTimeRange.last30Days)
                Text(String(localized: "Range.1Y", table: "Analytics")).tag(AnalyticsTimeRange.lastYear)
                Text(String(localized: "Range.All", table: "Analytics")).tag(AnalyticsTimeRange.allTime)
            }
            .pickerStyle(.segmented)

            AnalyticsHeroCard(analytics: data)
            AnalyticsOverviewGrid(analytics: data)
                .contentTransition(.numericText())

            if horizontalSizeClass == .regular {
                HStack(alignment: .top, spacing: 16) {
                    VStack(spacing: 16) {
                        if !data.topTopics.isEmpty {
                            AnalyticsTopicCloudCard(topics: data.topTopics)
                        }
                        AnalyticsActivityChartCard(analytics: data)
                        if !data.feedPulse.isEmpty {
                            AnalyticsFeedPulseCard(pulse: data.feedPulse) { feedID in
                                store.navigate(to: .feed(feedID))
                            }
                        }
                        AnalyticsFeedsCard(analytics: data) { feedID in
                            store.navigate(to: .feed(feedID))
                        }
                        if !data.topAuthors.isEmpty {
                            AnalyticsAuthorsCard(authors: data.topAuthors)
                        }
                    }
                    .frame(maxWidth: .infinity)

                    VStack(spacing: 16) {
                        if !data.records.isEmpty {
                            AnalyticsRecordsCard(records: data.records)
                        }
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
                if !data.topTopics.isEmpty {
                    AnalyticsTopicCloudCard(topics: data.topTopics)
                }
                if !data.feedPulse.isEmpty {
                    AnalyticsFeedPulseCard(pulse: data.feedPulse) { feedID in
                        store.navigate(to: .feed(feedID))
                    }
                }
                AnalyticsActivityChartCard(analytics: data)
                if !data.records.isEmpty {
                    AnalyticsRecordsCard(records: data.records)
                }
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
        .animation(.snappy(duration: 0.25), value: selectedRange)
    }

    private func loadAnalytics() async {
        let database = DatabaseManager.shared
        let feeds = feedManager.feeds
        let listCount = feedManager.lists.count
        let range = selectedRange
        let loaded = await Task.detached(priority: .userInitiated) {
            try? database.readingAnalytics(feeds: feeds, listCount: listCount, range: range)
        }.value
        guard !Task.isCancelled else { return }
        analytics = loaded
        hasLoaded = true
    }
}
