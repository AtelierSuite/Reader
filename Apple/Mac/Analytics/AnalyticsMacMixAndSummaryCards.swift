import Hanami
import SwiftUI

struct AnalyticsMacContentMixCard: View {

    let sections: [AnalyticsSectionShare]

    private var totalRead: Int {
        sections.reduce(0) { partialResult, share in
            partialResult + share.readCount
        }
    }

    private var displayedSections: [AnalyticsSectionShare] {
        Array(sections.prefix(6))
    }

    var body: some View {
        AnalyticsMacCard(
            title: String(localized: "Sources.Title", table: "Analytics"),
            symbolName: "square.stack.3d.up.fill",
            accentColor: .teal
        ) {
            if totalRead > 0 {
                GeometryReader { proxy in
                    HStack(spacing: 2) {
                        ForEach(displayedSections) { share in
                            let fraction = Double(share.readCount) / Double(totalRead)
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(color(for: share.section))
                                .frame(width: max(4, proxy.size.width * fraction))
                        }
                    }
                }
                .frame(height: 12)
                .clipShape(Capsule())

                VStack(spacing: 8) {
                    ForEach(displayedSections) { share in
                        HStack(spacing: 8) {
                            Circle()
                                .fill(color(for: share.section))
                                .frame(width: 8, height: 8)
                            Text(share.section.localizedTitle)
                                .font(.subheadline)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            let shareRate = Double(share.readCount) / Double(totalRead)
                            Text(AnalyticsFormatting.formattedRate(shareRate))
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                            Text(share.readCount.formatted())
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(.primary)
                        }
                    }
                }
            }
        }
    }

    private func color(for section: FeedSection) -> Color {
        if let tint = section.providerTint, tint != .primary {
            return tint
        }
        switch section {
        case .feeds: return .accentColor
        case .podcasts: return .purple
        default: return .secondary
        }
    }
}

struct AnalyticsMacAuthorsCard: View {

    let authors: [AnalyticsAuthorRank]

    var body: some View {
        AnalyticsMacCard(
            title: String(localized: "Authors.Title", table: "Analytics"),
            symbolName: "person.2.fill",
            accentColor: .mint
        ) {
            let maximumCount = authors.first?.count ?? 1
            VStack(spacing: 12) {
                ForEach(Array(authors.enumerated()), id: \.element.id) { index, author in
                    AnalyticsMacRankedBarRow(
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

struct AnalyticsMacLibrarySummaryCard: View {

    let analytics: ReadingAnalytics

    var body: some View {
        AnalyticsMacCard(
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
