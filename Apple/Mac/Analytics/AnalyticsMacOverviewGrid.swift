import Hanami
import SwiftUI

struct AnalyticsMacOverviewGrid: View {

    let analytics: ReadingAnalytics

    private let columns = [
        GridItem(.adaptive(minimum: 180), spacing: 16)
    ]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 16) {
            AnalyticsMacMetricTile(
                title: String(localized: "Overview.ContentRead", table: "Analytics"),
                value: analytics.totalRead.formatted(),
                subtitle: String(
                    localized: "Overview.ReadRate.\(AnalyticsFormatting.formattedRate(analytics.readRate))",
                    table: "Analytics"
                ),
                symbolName: "book.closed.fill",
                tint: .blue
            )

            AnalyticsMacMetricTile(
                title: String(localized: "Overview.Streak", table: "Analytics"),
                value: streakValue,
                subtitle: bestStreakSubtitle,
                symbolName: "flame.fill",
                tint: .orange
            )

            AnalyticsMacMetricTile(
                title: String(localized: "Overview.ThisWeek", table: "Analytics"),
                value: analytics.readLast7Days.formatted(),
                subtitle: weeklySubtitle,
                symbolName: "chart.line.uptrend.xyaxis",
                tint: .green
            )

            AnalyticsMacMetricTile(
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
