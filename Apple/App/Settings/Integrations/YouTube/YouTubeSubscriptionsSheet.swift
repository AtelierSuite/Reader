import Hanami
import SwiftUI

struct YouTubeSubscriptionsSheet: View {

    @Environment(FeedManager.self) private var feedManager
    @Environment(\.dismiss) private var dismiss

    @State private var subscriptions: [YouTubeSubscription] = []
    @State private var selectedChannelIDs: Set<String> = []
    @State private var searchText = ""
    @State private var isLoading = true
    @State private var didFailToLoad = false

    private var trimmedSearchText: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredSubscriptions: [YouTubeSubscription] {
        guard !trimmedSearchText.isEmpty else { return subscriptions }
        return subscriptions.filter { subscription in
            subscription.title.localizedCaseInsensitiveContains(trimmedSearchText)
                || (subscription.handle?.localizedCaseInsensitiveContains(trimmedSearchText) ?? false)
        }
    }

    private var importableSubscriptions: [YouTubeSubscription] {
        subscriptions.filter { !feedManager.hasYouTubeSubscriptionFeed($0) }
    }

    private var visibleImportableSubscriptions: [YouTubeSubscription] {
        filteredSubscriptions.filter { !feedManager.hasYouTubeSubscriptionFeed($0) }
    }

    private var isEverythingVisibleSelected: Bool {
        !visibleImportableSubscriptions.isEmpty
            && visibleImportableSubscriptions.allSatisfy { selectedChannelIDs.contains($0.channelID) }
    }

    @State private var importError: String?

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
        .alert(String(localized: "YouTube.ImportSubscriptions.ErrorTitle", table: "Integrations"),
               isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) {
            Button(role: .cancel) {}
        } message: {
            Text(importError ?? "")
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
                if !visibleImportableSubscriptions.isEmpty {
                    Section {
                        Button(isEverythingVisibleSelected
                               ? String(localized: "YouTube.ImportSubscriptions.DeselectAll", table: "Integrations")
                               : String(localized: "YouTube.ImportSubscriptions.SelectAll", table: "Integrations")) {
                            toggleSelectAll()
                        }
                    }
                }
                if !filteredSubscriptions.isEmpty {
                    Section {
                        ForEach(filteredSubscriptions) { subscription in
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
            .overlay {
                if filteredSubscriptions.isEmpty {
                    ContentUnavailableView.search(text: trimmedSearchText)
                }
            }
            .sheetSearchable(
                text: $searchText,
                prompt: String(localized: "Tabs.Search")
            )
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
        let visibleChannelIDs = visibleImportableSubscriptions.map(\.channelID)
        if isEverythingVisibleSelected {
            selectedChannelIDs.subtract(visibleChannelIDs)
        } else {
            selectedChannelIDs.formUnion(visibleChannelIDs)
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
        do {
            try feedManager.importYouTubeSubscriptions(chosen)
            dismiss()
        } catch {
            importError = error.localizedDescription
        }
    }
}
