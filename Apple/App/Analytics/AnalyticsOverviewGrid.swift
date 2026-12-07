import SwiftUI
import Hanami

struct AnalyticsOverviewGrid: View {

    let analytics: ReadingAnalytics
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private var columns: [GridItem] {
        let count = horizontalSizeClass == .regular ? 4 : 2
        return Array(repeating: GridItem(.flexible(), spacing: 16), count: count)
    }

    var body: some View {
        LazyVGrid(columns: columns, spacing: 16) {
            AnalyticsMetricTile(
                title: String(localized: "Overview.ContentRead", table: "Analytics"),
                value: analytics.totalRead.formatted(),
                subtitle: readRateSubtitle,
                symbolName: "book.closed.fill",
                tint: .blue
            )

            AnalyticsMetricTile(
                title: String(localized: "Overview.Streak", table: "Analytics"),
                value: streakValue,
                subtitle: bestStreakSubtitle,
                symbolName: "flame.fill",
                tint: .orange
            )

            AnalyticsMetricTile(
                title: String(localized: "Overview.ThisWeek", table: "Analytics"),
                value: analytics.readLast7Days.formatted(),
                subtitle: weeklySubtitle,
                symbolName: "chart.line.uptrend.xyaxis",
                tint: .green
            )

            AnalyticsMetricTile(
                title: String(localized: "Overview.UnreadQueue", table: "Analytics"),
                value: analytics.totalUnread.formatted(),
                subtitle: String(
                    localized: "Overview.FeedsCount.\(analytics.feedCount.formatted())",
                    table: "Analytics"
                ),
                symbolName: "tray.full.fill",
                tint: .indigo
            )
        }
    }

    private var readRateSubtitle: String {
        String(
            localized: "Overview.ReadRate.\(AnalyticsFormatting.formattedRate(analytics.readRate))",
            table: "Analytics"
        )
    }

    private var streakValue: String {
        guard analytics.currentStreak > 0 else { return "-" }
        return String(
            localized: "Overview.StreakDays.\(analytics.currentStreak.formatted())",
            table: "Analytics"
        )
    }

    private var bestStreakSubtitle: String {
        guard analytics.longestStreak > 0 else {
            return String(localized: "Overview.StartStreak", table: "Analytics")
        }
        return String(
            localized: "Overview.BestStreak.\(analytics.longestStreak.formatted())",
            table: "Analytics"
        )
    }

    private var weeklySubtitle: String {
        if let trend = analytics.weeklyTrendPercent {
            let signed = trend >= 0 ? "+\(trend)%" : "\(trend)%"
            return String(localized: "Overview.VsLastWeek.\(signed)", table: "Analytics")
        }
        let average = AnalyticsFormatting.formattedDailyAverage(analytics.dailyAverageLast30Days)
        return String(localized: "Overview.PerDay.\(average)", table: "Analytics")
    }
}
