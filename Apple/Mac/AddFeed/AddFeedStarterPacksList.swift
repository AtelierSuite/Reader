import Hanami
import SwiftUI

struct AddFeedStarterPacksList: View {

    let feedManager: FeedManager
    let subscribedURLs: Set<String>
    @State private var topics = SuggestedFeedsLoader.topicsForCurrentRegion()
    @State private var addingPackTitles: Set<String> = []

    var body: some View {
        List {
            Section {
                ForEach(topics, id: \.title) { topic in
                    AddFeedStarterPackMacRow(
                        topic: topic,
                        isAdded: isPackAdded(topic),
                        isAdding: addingPackTitles.contains(topic.title),
                        onAdd: { addPack(topic) }
                    )
                }
            } header: {
                Text(String(localized: "SuggestedFeeds.StarterPacks.Header", table: "Feeds"))
            } footer: {
                Text(String(localized: "SuggestedFeeds.StarterPacks.Footer", table: "Feeds"))
            }
        }
        .listStyle(.inset)
    }

    private func isPackAdded(_ topic: SuggestedTopic) -> Bool {
        let packSites = topic.starterPackSites
        return !packSites.isEmpty && packSites.allSatisfy { subscribedURLs.contains($0.feedUrl) }
    }

    private func addPack(_ topic: SuggestedTopic) {
        guard !addingPackTitles.contains(topic.title) else { return }
        let sitesToAdd = topic.starterPackSites.filter { !subscribedURLs.contains($0.feedUrl) }
        guard !sitesToAdd.isEmpty else { return }
        addingPackTitles.insert(topic.title)
        Task {
            defer { addingPackTitles.remove(topic.title) }
            for site in sitesToAdd {
                let inferredSiteURL = FeedProviderRegistry.inferredSiteURL(forFeedURL: site.feedUrl) ?? ""
                _ = try? await feedManager.addFeedFetchingMetadata(
                    url: site.feedUrl,
                    title: site.title,
                    siteURL: inferredSiteURL
                )
            }
        }
    }
}

private struct AddFeedStarterPackMacRow: View {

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
        HStack(spacing: 10) {
            Image(systemName: topic.systemImage)
                .foregroundStyle(.accent)
                .frame(width: 20)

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
                Label(
                    String(localized: "SuggestedFeeds.StarterPacks.Added", table: "Feeds"),
                    systemImage: "checkmark.circle.fill"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            } else if isAdding {
                ProgressView()
                    .controlSize(.small)
            } else {
                Button(
                    String(localized: "SuggestedFeeds.StarterPacks.AddPack", table: "Feeds"),
                    action: onAdd
                )
                .controlSize(.small)
            }
        }
        .padding(.vertical, 2)
    }
}
