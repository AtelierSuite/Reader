import Hanami
import SwiftUI

struct AnalyticsMacFeedsCard: View {

    enum RankingMode: Hashable {
        case mostRead
        case mostUnread
    }

    let analytics: ReadingAnalytics
    let onSelectFeed: (Int64) -> Void

    @State private var mode: RankingMode = .mostRead

    private var activeRanks: [AnalyticsFeedRank] {
        switch mode {
        case .mostRead: analytics.topReadFeeds
        case .mostUnread: analytics.topUnreadFeeds
        }
    }

    private var barTint: Color {
        switch mode {
        case .mostRead: .blue
        case .mostUnread: .orange
        }
    }

    var body: some View {
        AnalyticsMacCard(
            title: String(localized: "Feeds.Title", table: "Analytics"),
            symbolName: "star.fill",
            accentColor: barTint
        ) {
            if !analytics.topUnreadFeeds.isEmpty {
                Picker(String(localized: "Feeds.Title", table: "Analytics"), selection: $mode) {
                    Text(String(localized: "Feeds.MostRead", table: "Analytics"))
                        .tag(RankingMode.mostRead)
                    Text(String(localized: "Feeds.MostUnread", table: "Analytics"))
                        .tag(RankingMode.mostUnread)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            if activeRanks.isEmpty {
                Text(String(localized: "Feeds.Empty", table: "Analytics"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                let maximumCount = activeRanks.first?.count ?? 1
                VStack(spacing: 12) {
                    ForEach(Array(activeRanks.enumerated()), id: \.element.id) { index, item in
                        Button {
                            onSelectFeed(item.feedID)
                        } label: {
                            AnalyticsMacRankedBarRow(
                                rank: index + 1,
                                title: item.title,
                                count: item.count,
                                maximumCount: maximumCount,
                                tint: barTint
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}
