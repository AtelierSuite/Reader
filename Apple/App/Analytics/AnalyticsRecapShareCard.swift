import SwiftUI
import Hanami

struct AnalyticsRecapPosterView: View {

    let analytics: ReadingAnalytics

    private var maximumDailyCount: Int {
        analytics.heatmapDays.map(\.count).max() ?? 0
    }

    private var weekColumns: [[AnalyticsDailyPoint]] {
        let days = analytics.heatmapDays
        guard !days.isEmpty else { return [] }
        return stride(from: 0, to: days.count, by: 7).map { startIndex in
            let endIndex = min(startIndex + 7, days.count)
            return Array(days[startIndex..<endIndex])
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "chart.bar.xaxis")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.white)
                    Text(String(localized: "Recap.BrandTitle", table: "Analytics"))
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.white)
                }
                Spacer()
                Text(rangeTitle)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.white.opacity(0.2), in: Capsule())
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    Image(analytics.archetype.assetName)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 38, height: 38)
                    Text(archetypeTitle)
                        .font(.title2.weight(.heavy))
                        .foregroundStyle(.white)
                }
                Text(archetypeSubtitle)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.88))
            }

            if !weekColumns.isEmpty {
                HStack(spacing: 4) {
                    ForEach(Array(weekColumns.enumerated()), id: \.offset) { _, week in
                        VStack(spacing: 4) {
                            ForEach(week) { point in
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(heatmapFill(for: point.count))
                                    .frame(width: 20, height: 20)
                            }
                        }
                    }
                }
                .padding(12)
                .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 12),
                    GridItem(.flexible(), spacing: 12)
                ],
                spacing: 12
            ) {
                recapStat(
                    title: String(localized: "Overview.ContentRead", table: "Analytics"),
                    value: analytics.totalRead.formatted()
                )
                recapStat(
                    title: String(localized: "Overview.Streak", table: "Analytics"),
                    value: analytics.currentStreak > 0
                        ? String(localized: "Overview.StreakDays.\(analytics.currentStreak.formatted())", table: "Analytics")
                        : "-"
                )
                if let topFeed = analytics.topReadFeeds.first {
                    recapStat(
                        title: String(localized: "Feeds.Title", table: "Analytics"),
                        value: topFeed.title
                    )
                }
                if let topTopic = analytics.topTopics.first {
                    recapStat(
                        title: String(localized: "TopicCloud.Title", table: "Analytics"),
                        value: topTopic.name
                    )
                }
            }
        }
        .padding(24)
        .frame(width: 360)
        .background(
            LinearGradient(
                colors: [
                    Color(red: 0.91, green: 0.28, blue: 0.56),
                    Color(red: 0.62, green: 0.22, blue: 0.68),
                    Color(red: 0.24, green: 0.16, blue: 0.45)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    private func recapStat(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white.opacity(0.75))
                .lineLimit(1)
            Text(value)
                .font(.headline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func heatmapFill(for count: Int) -> Color {
        guard count > 0, maximumDailyCount > 0 else {
            return .white.opacity(0.14)
        }
        let ratio = Double(count) / Double(maximumDailyCount)
        return .white.opacity(0.35 + ratio * 0.65)
    }

    private var rangeTitle: String {
        switch analytics.range {
        case .last7Days: String(localized: "Range.7D", table: "Analytics")
        case .last30Days: String(localized: "Range.30D", table: "Analytics")
        case .lastYear: String(localized: "Range.1Y", table: "Analytics")
        case .allTime: String(localized: "Range.All", table: "Analytics")
        }
    }

    private var archetypeTitle: String {
        switch analytics.archetype {
        case .dawnNewsHound: String(localized: "Archetype.DawnNewsHound.Title", table: "Analytics")
        case .midnightDeepDiver: String(localized: "Archetype.MidnightDeepDiver.Title", table: "Analytics")
        case .podcastCommuter: String(localized: "Archetype.PodcastCommuter.Title", table: "Analytics")
        case .videoExplorer: String(localized: "Archetype.VideoExplorer.Title", table: "Analytics")
        case .selectiveCurator: String(localized: "Archetype.SelectiveCurator.Title", table: "Analytics")
        case .streakChampion: String(localized: "Archetype.StreakChampion.Title", table: "Analytics")
        case .eveningUnwinder: String(localized: "Archetype.EveningUnwinder.Title", table: "Analytics")
        case .avidReader: String(localized: "Archetype.AvidReader.Title", table: "Analytics")
        }
    }

    private var archetypeSubtitle: String {
        switch analytics.archetype {
        case .dawnNewsHound: String(localized: "Archetype.DawnNewsHound.Subtitle", table: "Analytics")
        case .midnightDeepDiver: String(localized: "Archetype.MidnightDeepDiver.Subtitle", table: "Analytics")
        case .podcastCommuter: String(localized: "Archetype.PodcastCommuter.Subtitle", table: "Analytics")
        case .videoExplorer: String(localized: "Archetype.VideoExplorer.Subtitle", table: "Analytics")
        case .selectiveCurator: String(localized: "Archetype.SelectiveCurator.Subtitle", table: "Analytics")
        case .streakChampion: String(localized: "Archetype.StreakChampion.Subtitle", table: "Analytics")
        case .eveningUnwinder: String(localized: "Archetype.EveningUnwinder.Subtitle", table: "Analytics")
        case .avidReader: String(localized: "Archetype.AvidReader.Subtitle", table: "Analytics")
        }
    }
}

struct AnalyticsRecapShareSheet: View {

    let analytics: ReadingAnalytics
    @Environment(\.dismiss) private var dismiss
    @State private var renderedImage: UIImage?

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                AnalyticsRecapPosterView(analytics: analytics)
                    .shadow(color: .black.opacity(0.18), radius: 20, y: 10)

                if let renderedImage {
                    ShareLink(
                        item: Image(uiImage: renderedImage),
                        preview: SharePreview(
                            String(localized: "Recap.BrandTitle", table: "Analytics"),
                            image: Image(uiImage: renderedImage)
                        )
                    ) {
                        Label(
                            String(localized: "Recap.ShareButton", table: "Analytics"),
                            systemImage: "square.and.arrow.up"
                        )
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(.horizontal, 24)
                }
            }
            .padding(.vertical, 24)
            .navigationTitle(String(localized: "Recap.Title", table: "Analytics"))
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .close) {
                        dismiss()
                    }
                }
            }
            .task {
                let renderer = ImageRenderer(content: AnalyticsRecapPosterView(analytics: analytics))
                renderer.scale = 3.0
                renderedImage = renderer.uiImage
            }
        }
    }
}
