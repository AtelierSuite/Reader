import SwiftUI
import Hanami

struct AnalyticsHeroCard: View {

    let analytics: ReadingAnalytics

    @State private var selectedDay: AnalyticsDailyPoint?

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
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 14) {
                Image(analytics.archetype.assetName)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 48, height: 48)

                VStack(alignment: .leading, spacing: 4) {
                    Text(archetypeTitle)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.primary)
                    Text(archetypeSubtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }

            if !weekColumns.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(String(localized: "Heatmap.Title", table: "Analytics"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        if let selectedDay {
                            Text("\(selectedDay.date.formatted(date: .abbreviated, time: .omitted)) · \(selectedDay.count.formatted())")
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(Color.accentColor)
                                .contentTransition(.numericText())
                        } else {
                            Text(String(localized: "Heatmap.Weeks", table: "Analytics"))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }

                    HStack(spacing: 4) {
                        ForEach(Array(weekColumns.enumerated()), id: \.offset) { _, week in
                            VStack(spacing: 4) {
                                ForEach(week) { point in
                                    let isSelected = selectedDay?.date == point.date
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .fill(heatmapColor(for: point.count))
                                        .aspectRatio(1, contentMode: .fit)
                                        .overlay {
                                            if isSelected {
                                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                                    .strokeBorder(Color.primary, lineWidth: 1.5)
                                            }
                                        }
                                        .onTapGesture {
                                            withAnimation(.snappy(duration: 0.2)) {
                                                selectedDay = isSelected ? nil : point
                                            }
                                        }
                                }
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }

                    HStack(spacing: 4) {
                        Text(String(localized: "Heatmap.Less", table: "Analytics"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        ForEach(0..<5, id: \.self) { level in
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(legendColor(level: level))
                                .frame(width: 10, height: 10)
                        }
                        Text(String(localized: "Heatmap.More", table: "Analytics"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(.fill.tertiary)
        )
    }

    private func heatmapColor(for count: Int) -> Color {
        guard count > 0, maximumDailyCount > 0 else {
            return Color.primary.opacity(0.07)
        }
        let ratio = Double(count) / Double(maximumDailyCount)
        switch ratio {
        case ..<0.25: return Color.accentColor.opacity(0.28)
        case ..<0.5: return Color.accentColor.opacity(0.52)
        case ..<0.75: return Color.accentColor.opacity(0.76)
        default: return Color.accentColor
        }
    }

    private func legendColor(level: Int) -> Color {
        switch level {
        case 0: return Color.primary.opacity(0.07)
        case 1: return Color.accentColor.opacity(0.28)
        case 2: return Color.accentColor.opacity(0.52)
        case 3: return Color.accentColor.opacity(0.76)
        default: return Color.accentColor
        }
    }

    private var archetypeColor: Color {
        switch analytics.archetype {
        case .dawnNewsHound: .orange
        case .midnightDeepDiver: .indigo
        case .podcastCommuter: .purple
        case .videoExplorer: .red
        case .selectiveCurator: .yellow
        case .streakChampion: .orange
        case .eveningUnwinder: .pink
        case .avidReader: .accentColor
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
