import SwiftUI
import Hanami

struct AnalyticsAuthorsCard: View {

    let authors: [AnalyticsAuthorRank]

    var body: some View {
        AnalyticsCard(
            title: String(localized: "Authors.Title", table: "Analytics"),
            symbolName: "person.2.fill",
            accentColor: .mint
        ) {
            let maximumCount = authors.first?.count ?? 1
            VStack(spacing: 12) {
                ForEach(Array(authors.enumerated()), id: \.element.id) { index, author in
                    AnalyticsRankedBarRow(
                        rank: index + 1,
                        title: author.name,
                        count: author.count,
                        maximumCount: maximumCount,
                        tint: .mint
                    )
                }
            }
        }
    }
}

struct AnalyticsLibrarySummaryCard: View {

    let analytics: ReadingAnalytics

    var body: some View {
        AnalyticsCard(
            title: String(localized: "Library.Title", table: "Analytics"),
            symbolName: "books.vertical.fill",
            accentColor: .secondary
        ) {
            VStack(spacing: 10) {
                summaryRow(
                    title: String(localized: "Library.TotalContent", table: "Analytics"),
                    value: analytics.totalItems.formatted()
                )
                Divider()
                summaryRow(
                    title: String(localized: "Library.TotalFeeds", table: "Analytics"),
                    value: analytics.feedCount.formatted()
                )
                if analytics.mutedFeedCount > 0 {
                    Divider()
                    summaryRow(
                        title: String(localized: "Library.MutedFeeds", table: "Analytics"),
                        value: analytics.mutedFeedCount.formatted()
                    )
                }
                if analytics.listCount > 0 {
                    Divider()
                    summaryRow(
                        title: String(localized: "Library.Lists", table: "Analytics"),
                        value: analytics.listCount.formatted()
                    )
                }
            }
        }
    }

    private func summaryRow(title: String, value: String) -> some View {
        HStack {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.primary)
        }
    }
}
