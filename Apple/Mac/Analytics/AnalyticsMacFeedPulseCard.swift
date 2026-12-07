import Hanami
import SwiftUI

struct AnalyticsMacFeedPulseCard: View {

    enum PulseTab: Hashable {
        case cantMiss
        case noiseMakers
        case quiet
    }

    let pulse: AnalyticsFeedPulse
    let onSelectFeed: (Int64) -> Void

    @State private var selectedTab: PulseTab = .cantMiss

    private var availableTabs: [PulseTab] {
        var tabs: [PulseTab] = []
        if !pulse.cantMissFeeds.isEmpty { tabs.append(.cantMiss) }
        if !pulse.noiseMakers.isEmpty { tabs.append(.noiseMakers) }
        if !pulse.quietFeeds.isEmpty { tabs.append(.quiet) }
        return tabs
    }

    private var activeTab: PulseTab {
        if availableTabs.contains(selectedTab) {
            return selectedTab
        }
        return availableTabs.first ?? .cantMiss
    }

    var body: some View {
        AnalyticsMacCard(
            title: String(localized: "FeedPulse.Title", table: "Analytics"),
            symbolName: "waveform.path.ecg",
            accentColor: accentColor(for: activeTab)
        ) {
            if availableTabs.count > 1 {
                Picker(String(localized: "FeedPulse.Title", table: "Analytics"), selection: $selectedTab) {
                    ForEach(availableTabs, id: \.self) { tab in
                        Text(tabTitle(for: tab)).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            switch activeTab {
            case .cantMiss:
                engagementList(pulse.cantMissFeeds, tint: .green)
            case .noiseMakers:
                engagementList(pulse.noiseMakers, tint: .orange)
            case .quiet:
                quietList(pulse.quietFeeds)
            }
        }
    }

    private func engagementList(_ feeds: [AnalyticsFeedEngagement], tint: Color) -> some View {
        VStack(spacing: 12) {
            ForEach(feeds) { item in
                Button {
                    onSelectFeed(item.feedID)
                } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 8) {
                            Text(item.title)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            Text("\(item.openedCount.formatted()) / \(item.publishedCount.formatted())")
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                            Text(AnalyticsFormatting.formattedRate(item.openRate))
                                .font(.subheadline.weight(.bold))
                                .monospacedDigit()
                                .foregroundStyle(tint)
                        }

                        GeometryReader { proxy in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(.quaternary)
                                Capsule()
                                    .fill(tint.gradient)
                                    .frame(width: max(6, proxy.size.width * item.openRate))
                            }
                        }
                        .frame(height: 6)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func quietList(_ feeds: [AnalyticsQuietFeed]) -> some View {
        VStack(spacing: 10) {
            ForEach(feeds) { item in
                Button {
                    onSelectFeed(item.feedID)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "zzz")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(item.title)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        Text(
                            String(
                                localized: "FeedPulse.SilentDays.\(item.silentDays.formatted())",
                                table: "Analytics"
                            )
                        )
                        .font(.caption.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func tabTitle(for tab: PulseTab) -> String {
        switch tab {
        case .cantMiss: String(localized: "FeedPulse.CantMiss", table: "Analytics")
        case .noiseMakers: String(localized: "FeedPulse.NoiseMakers", table: "Analytics")
        case .quiet: String(localized: "FeedPulse.Quiet", table: "Analytics")
        }
    }

    private func accentColor(for tab: PulseTab) -> Color {
        switch tab {
        case .cantMiss: .green
        case .noiseMakers: .orange
        case .quiet: .secondary
        }
    }
}
