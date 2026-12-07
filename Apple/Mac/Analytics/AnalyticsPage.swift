import Hanami
import SwiftUI

struct AnalyticsPage: View {

    let feedManager: FeedManager
    let actions: TodayActions
    let revisions: WindowDataRevisions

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
                    VStack(spacing: 16) {
                        HStack(spacing: 12) {
                            Picker(String(localized: "Range.Title", table: "Analytics"), selection: $selectedRange) {
                                Text(String(localized: "Range.7D", table: "Analytics")).tag(AnalyticsTimeRange.last7Days)
                                Text(String(localized: "Range.30D", table: "Analytics")).tag(AnalyticsTimeRange.last30Days)
                                Text(String(localized: "Range.1Y", table: "Analytics")).tag(AnalyticsTimeRange.lastYear)
                                Text(String(localized: "Range.All", table: "Analytics")).tag(AnalyticsTimeRange.allTime)
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .frame(maxWidth: 320)

                            Spacer()

                            Button {
                                isShowingRecapSheet = true
                            } label: {
                                Label(
                                    String(localized: "Recap.ShareButton", table: "Analytics"),
                                    systemImage: "square.and.arrow.up"
                                )
                            }
                            .buttonStyle(.bordered)
                        }

                        AnalyticsMacHeroCard(analytics: analytics)
                        AnalyticsMacOverviewGrid(analytics: analytics)
                            .contentTransition(.numericText())

                        HStack(alignment: .top, spacing: 16) {
                            VStack(spacing: 16) {
                                if !analytics.topTopics.isEmpty {
                                    AnalyticsMacTopicCloudCard(topics: analytics.topTopics) { topic in
                                        if topic.isPerson {
                                            actions.open(.person(topic.name))
                                        } else {
                                            actions.open(.topic(topic.name))
                                        }
                                    }
                                }
                                AnalyticsMacActivityCard(analytics: analytics)
                                if !analytics.feedPulse.isEmpty {
                                    AnalyticsMacFeedPulseCard(pulse: analytics.feedPulse) { feedID in
                                        actions.open(.feed(feedID))
                                    }
                                }
                                AnalyticsMacFeedsCard(analytics: analytics) { feedID in
                                    actions.open(.feed(feedID))
                                }
                                if !analytics.topAuthors.isEmpty {
                                    AnalyticsMacAuthorsCard(authors: analytics.topAuthors)
                                }
                            }
                            .frame(maxWidth: .infinity)

                            VStack(spacing: 16) {
                                if !analytics.records.isEmpty {
                                    AnalyticsMacRecordsCard(records: analytics.records) { articleID in
                                        actions.open(.article(articleID))
                                    }
                                }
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
                    .animation(.snappy(duration: 0.25), value: selectedRange)
                }
            } else {
                ContentUnavailableView(
                    String(localized: "Empty.Title", table: "Analytics"),
                    systemImage: "chart.bar.xaxis",
                    description: Text(String(localized: "Empty.Description", table: "Analytics"))
                )
            }
        }
        .sheet(isPresented: $isShowingRecapSheet) {
            if let analytics {
                AnalyticsMacRecapSheet(analytics: analytics)
            }
        }
        .task(id: "\(revisions.dataRevision)|\(selectedRange.rawValue)") {
            await loadAnalytics()
        }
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
