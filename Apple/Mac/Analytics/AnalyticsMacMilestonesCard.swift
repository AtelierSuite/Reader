import Hanami
import SwiftUI

struct AnalyticsMacMilestonesCard: View {

    let analytics: ReadingAnalytics

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        AnalyticsMacCard(
            title: String(localized: "Milestones.Title", table: "Analytics"),
            symbolName: "sparkles",
            accentColor: .pink
        ) {
            LazyVGrid(columns: columns, spacing: 12) {
                if analytics.totalRead > 0 {
                    milestoneCell(
                        symbolName: "books.vertical.fill",
                        tint: .purple,
                        title: String(localized: "Milestones.BooksEquivalent", table: "Analytics"),
                        value: String(
                            localized: "Milestones.BooksCount.\(AnalyticsFormatting.formattedBooks(analytics.estimatedBooksEquivalent))",
                            table: "Analytics"
                        )
                    )
                }

                milestoneCell(
                    symbolName: "bookmark.fill",
                    tint: .yellow,
                    title: String(localized: "Milestones.Bookmarked", table: "Analytics"),
                    value: analytics.bookmarkedCount.formatted()
                )

                if analytics.totalMediaDurationSeconds >= 60 {
                    milestoneCell(
                        symbolName: "headphones",
                        tint: .pink,
                        title: String(localized: "Milestones.MediaTime", table: "Analytics"),
                        value: AnalyticsFormatting.formattedDuration(seconds: analytics.totalMediaDurationSeconds)
                    )
                }

                if let busiest = analytics.busiestWeekday {
                    milestoneCell(
                        symbolName: "calendar",
                        tint: .teal,
                        title: String(localized: "Milestones.FavoriteDay", table: "Analytics"),
                        value: AnalyticsFormatting.fullWeekdayName(for: busiest.weekday)
                    )
                }

                if let spanDays = analytics.archiveSpanDays {
                    milestoneCell(
                        symbolName: "clock.arrow.circlepath",
                        tint: .cyan,
                        title: String(localized: "Milestones.ArchiveSpan", table: "Analytics"),
                        value: String(
                            localized: "Overview.StreakDays.\(spanDays.formatted())",
                            table: "Analytics"
                        )
                    )
                }

                let intelligenceTotal = analytics.summarizedCount + analytics.translatedCount
                if intelligenceTotal > 0 {
                    milestoneCell(
                        symbolName: "wand.and.stars",
                        tint: .mint,
                        title: String(localized: "Milestones.AIAssisted", table: "Analytics"),
                        value: intelligenceTotal.formatted()
                    )
                }
            }
        }
    }

    private func milestoneCell(
        symbolName: String,
        tint: Color,
        title: String,
        value: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: symbolName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Text(value)
                .font(.headline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.quaternary.opacity(0.7))
        )
    }
}
