import Hanami
import SwiftUI

struct AnalyticsMacRecordsCard: View {

    let records: AnalyticsRecords
    let onSelectArticle: (Int64) -> Void

    var body: some View {
        AnalyticsMacCard(
            title: String(localized: "Records.Title", table: "Analytics"),
            symbolName: "trophy.fill",
            accentColor: .yellow
        ) {
            VStack(spacing: 12) {
                if let fastestClick = records.fastestClick {
                    Button {
                        onSelectArticle(fastestClick.articleID)
                    } label: {
                        recordRow(
                            symbolName: "bolt.fill",
                            tint: .yellow,
                            label: String(localized: "Records.FastestClick", table: "Analytics"),
                            badge: AnalyticsFormatting.formattedShortDelay(seconds: fastestClick.delaySeconds),
                            headline: fastestClick.title,
                            detail: fastestClick.feedTitle
                        )
                    }
                    .buttonStyle(.plain)
                }

                if let mostReread = records.mostReread {
                    if records.fastestClick != nil { Divider() }
                    Button {
                        onSelectArticle(mostReread.articleID)
                    } label: {
                        recordRow(
                            symbolName: "arrow.counterclockwise",
                            tint: .purple,
                            label: String(localized: "Records.MostReread", table: "Analytics"),
                            badge: String(
                                localized: "Records.OpenCount.\(mostReread.openCount.formatted())",
                                table: "Analytics"
                            ),
                            headline: mostReread.title,
                            detail: mostReread.feedTitle
                        )
                    }
                    .buttonStyle(.plain)
                }

                if let throwback = records.deepestThrowback {
                    if records.fastestClick != nil || records.mostReread != nil { Divider() }
                    Button {
                        onSelectArticle(throwback.articleID)
                    } label: {
                        recordRow(
                            symbolName: "clock.arrow.circlepath",
                            tint: .cyan,
                            label: String(localized: "Records.DeepestThrowback", table: "Analytics"),
                            badge: String(
                                localized: "Overview.StreakDays.\(throwback.ageDays.formatted())",
                                table: "Analytics"
                            ),
                            headline: throwback.title,
                            detail: throwback.feedTitle
                        )
                    }
                    .buttonStyle(.plain)
                }

                if let mood = records.readingMood {
                    if records.fastestClick != nil || records.mostReread != nil || records.deepestThrowback != nil {
                        Divider()
                    }
                    HStack(spacing: 10) {
                        Image(systemName: mood.symbolName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(moodColor(mood))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(String(localized: "Records.Mood", table: "Analytics"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(moodTitle(mood))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }

    private func recordRow(
        symbolName: String,
        tint: Color,
        label: String,
        badge: String,
        headline: String,
        detail: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: symbolName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(tint)
                Text(label)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Text(badge)
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(tint)
            }

            Text(headline)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(2)

            if !detail.isEmpty {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .contentShape(Rectangle())
    }

    private func moodTitle(_ mood: ReadingMood) -> String {
        switch mood {
        case .upbeat: String(localized: "Mood.Upbeat", table: "Analytics")
        case .balanced: String(localized: "Mood.Balanced", table: "Analytics")
        case .intense: String(localized: "Mood.Intense", table: "Analytics")
        }
    }

    private func moodColor(_ mood: ReadingMood) -> Color {
        switch mood {
        case .upbeat: .orange
        case .balanced: .teal
        case .intense: .pink
        }
    }
}
