import Hanami
import SwiftUI

struct YouTubeSubscriptionsSheet: View {

    @Environment(FeedManager.self) private var feedManager
    @Environment(\.dismiss) private var dismiss

    @State private var subscriptions: [YouTubeSubscription] = []
    @State private var selectedChannelIDs: Set<String> = []
    @State private var isLoading = true
    @State private var didFailToLoad = false

    private var importableSubscriptions: [YouTubeSubscription] {
        subscriptions.filter { !feedManager.hasYouTubeSubscriptionFeed($0) }
    }

    private var isEverythingSelected: Bool {
        !importableSubscriptions.isEmpty
            && importableSubscriptions.allSatisfy { selectedChannelIDs.contains($0.channelID) }
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(String(localized: "YouTube.ImportSubscriptions.Title", table: "Integrations"))
                .inlineNavigationTitle()
                .sheetActions {
                    Button(role: .cancel) {
                        dismiss()
                    }
                } trailing: {
                    Button(role: .confirm) {
                        importSelectedSubscriptions()
                    }
                    .disabled(selectedChannelIDs.isEmpty || isLoading)
                }
        }
        .task {
            await loadSubscriptions()
        }
    }

    @ViewBuilder
    private var content: some View {
        if isLoading {
            VStack(spacing: 12) {
                ProgressView()
                Text(String(localized: "YouTube.ImportSubscriptions.Loading", table: "Integrations"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if didFailToLoad {
            ContentUnavailableView {
                Label(
                    String(localized: "YouTube.ImportSubscriptions.ErrorTitle", table: "Integrations"),
                    systemImage: "exclamationmark.triangle"
                )
            } description: {
                Text(String(localized: "YouTube.ImportSubscriptions.ErrorDescription", table: "Integrations"))
            } actions: {
                Button(String(localized: "YouTube.ImportSubscriptions.Retry", table: "Integrations")) {
                    Task { await loadSubscriptions() }
                }
            }
        } else if subscriptions.isEmpty {
            ContentUnavailableView(
                String(localized: "YouTube.ImportSubscriptions.EmptyTitle", table: "Integrations"),
                systemImage: "tray",
                description: Text(String(localized: "YouTube.ImportSubscriptions.EmptyDescription", table: "Integrations"))
            )
        } else {
            List {
                if !importableSubscriptions.isEmpty {
                    Section {
                        Button(isEverythingSelected
                               ? String(localized: "YouTube.ImportSubscriptions.DeselectAll", table: "Integrations")
                               : String(localized: "YouTube.ImportSubscriptions.SelectAll", table: "Integrations")) {
                            toggleSelectAll()
                        }
                    }
                }
                Section {
                    ForEach(subscriptions) { subscription in
                        YouTubeSubscriptionRow(
                            subscription: subscription,
                            isAlreadyAdded: feedManager.hasYouTubeSubscriptionFeed(subscription),
                            isSelected: selectedChannelIDs.contains(subscription.channelID)
                        ) {
                            toggleSelection(of: subscription)
                        }
                    }
                }
            }
        }
    }

    private func toggleSelection(of subscription: YouTubeSubscription) {
        if selectedChannelIDs.contains(subscription.channelID) {
            selectedChannelIDs.remove(subscription.channelID)
        } else {
            selectedChannelIDs.insert(subscription.channelID)
        }
    }

    private func toggleSelectAll() {
        if isEverythingSelected {
            selectedChannelIDs.removeAll()
        } else {
            selectedChannelIDs = Set(importableSubscriptions.map(\.channelID))
        }
    }

    private func loadSubscriptions() async {
        isLoading = true
        didFailToLoad = false
        do {
            subscriptions = try await YouTubeWebSession.fetchSubscriptions()
            selectedChannelIDs = Set(importableSubscriptions.map(\.channelID))
        } catch {
            didFailToLoad = true
        }
        isLoading = false
    }

    private func importSelectedSubscriptions() {
        let chosen = importableSubscriptions.filter { selectedChannelIDs.contains($0.channelID) }
        guard !chosen.isEmpty else { return }
        try? feedManager.importYouTubeSubscriptions(chosen)
        dismiss()
    }
}
