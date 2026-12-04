import SwiftUI
import Hanami

struct AddFeedStarterPacksSection: View {

    let topics: [SuggestedTopic]
    let addedURLs: Set<String>
    let addingURLs: Set<String>
    let subscribedURLs: Set<String>
    let onAddPack: (SuggestedTopic) -> Void

    var body: some View {
        Section {
            ForEach(topics, id: \.title) { topic in
                AddFeedStarterPackRow(
                    topic: topic,
                    isAdded: isPackAdded(topic),
                    isAdding: isPackAdding(topic),
                    onAdd: { onAddPack(topic) }
                )
            }
        } header: {
            Text(String(localized: "SuggestedFeeds.StarterPacks.Header", table: "Feeds"))
        } footer: {
            Text(String(localized: "SuggestedFeeds.StarterPacks.Footer", table: "Feeds"))
        }
    }

    private func isPackAdded(_ topic: SuggestedTopic) -> Bool {
        let packSites = topic.starterPackSites
        return !packSites.isEmpty && packSites.allSatisfy { site in
            addedURLs.contains(site.feedUrl) || subscribedURLs.contains(site.feedUrl)
        }
    }

    private func isPackAdding(_ topic: SuggestedTopic) -> Bool {
        topic.starterPackSites.contains { addingURLs.contains($0.feedUrl) }
    }
}

private struct AddFeedStarterPackRow: View {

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
                .foregroundStyle(.accent)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(topic.localizedTitle)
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
