import SwiftUI
import Hanami

struct OnboardingStarterPacksSection: View {

    let topics: [SuggestedTopic]
    let subscribedURLs: Set<String>
    let addingPackTitles: Set<String>
    let onAddPack: (SuggestedTopic) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(String(localized: "SuggestedFeeds.StarterPacks.Header", table: "Feeds"))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            VStack(spacing: 0) {
                ForEach(Array(topics.enumerated()), id: \.element.title) { index, topic in
                    OnboardingStarterPackRow(
                        topic: topic,
                        isAdded: isPackAdded(topic),
                        isAdding: addingPackTitles.contains(topic.title),
                        onAdd: { onAddPack(topic) }
                    )
                    .padding(.horizontal)
                    .padding(.vertical, 12)

                    if index < topics.count - 1 {
                        Divider()
                            .padding(.leading)
                    }
                }
            }
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))

            Text(String(localized: "SuggestedFeeds.StarterPacks.Footer", table: "Feeds"))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private func isPackAdded(_ topic: SuggestedTopic) -> Bool {
        let packSites = topic.starterPackSites
        return !packSites.isEmpty && packSites.allSatisfy { subscribedURLs.contains($0.feedUrl) }
    }
}

private struct OnboardingStarterPackRow: View {

    let topic: SuggestedTopic
    let isAdded: Bool
    let isAdding: Bool
    let onAdd: () -> Void

    private var packSites: [SuggestedSite] {
        topic.starterPackSites
    }

    private var previewNames: String {
        packSites.prefix(3).map(\.title).joined(separator: ", ")
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: topic.systemImage)
                .font(.title3)
                .foregroundStyle(.accent)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(topic.localizedTitle)
                        .fontWeight(.medium)
                        .lineLimit(1)
                    Text(String(localized: "SuggestedFeeds.StarterPacks.FeedCount.\(packSites.count)", table: "Feeds"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(previewNames)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            if isAdded {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.green)
            } else if isAdding {
                ProgressView()
            } else {
                Button(action: onAdd) {
                    Text(String(localized: "SuggestedFeeds.StarterPacks.AddPack", table: "Feeds"))
                        .font(.subheadline.weight(.medium))
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.small)
            }
        }
    }
}
