import Hanami
import SwiftUI

struct MailNewsletterPickerSheet: View {

    @Environment(FeedManager.self) private var feedManager
    @Environment(\.dismiss) private var dismiss

    let account: MailAccount

    @State private var newsletters: [MailDiscoveredNewsletter] = []
    @State private var selectedFeedURLs: Set<String> = []
    @State private var searchText = ""
    @State private var isLoading = true
    @State private var errorMessage: String?

    private var trimmedSearchText: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredNewsletters: [MailDiscoveredNewsletter] {
        guard !trimmedSearchText.isEmpty else { return newsletters }
        return newsletters.filter { item in
            item.title.localizedCaseInsensitiveContains(trimmedSearchText)
                || item.subtitle.localizedCaseInsensitiveContains(trimmedSearchText)
        }
    }

    private var importableNewsletters: [MailDiscoveredNewsletter] {
        newsletters.filter { !feedManager.hasMailNewsletterFeed($0) }
    }

    private var visibleImportableNewsletters: [MailDiscoveredNewsletter] {
        filteredNewsletters.filter { !feedManager.hasMailNewsletterFeed($0) }
    }

    private var isEverythingVisibleSelected: Bool {
        !visibleImportableNewsletters.isEmpty
            && visibleImportableNewsletters.allSatisfy { selectedFeedURLs.contains($0.feedURL) }
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(String(localized: "Mail.Picker.Title", table: "Integrations"))
                .inlineNavigationTitle()
                .sheetActions {
                    Button(role: .cancel) {
                        dismiss()
                    }
                } trailing: {
                    Button(role: .confirm) {
                        importSelected()
                    }
                    .disabled(selectedFeedURLs.isEmpty || isLoading)
                }
        }
        .task {
            await scanMailbox()
        }
    }

    @ViewBuilder
    private var content: some View {
        if isLoading {
            VStack(spacing: 12) {
                ProgressView()
                Text(String(localized: "Mail.Picker.Scanning", table: "Integrations"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let errorMessage {
            ContentUnavailableView {
                Label(
                    String(localized: "Mail.Picker.ErrorTitle", table: "Integrations"),
                    systemImage: "exclamationmark.triangle"
                )
            } description: {
                Text(errorMessage)
            } actions: {
                Button(String(localized: "YouTube.ImportSubscriptions.Retry", table: "Integrations")) {
                    Task { await scanMailbox() }
                }
            }
        } else if newsletters.isEmpty {
            ContentUnavailableView(
                String(localized: "Mail.Picker.EmptyTitle", table: "Integrations"),
                systemImage: "envelope.open",
                description: Text(String(localized: "Mail.Picker.EmptyDescription", table: "Integrations"))
            )
        } else {
            List {
                if !visibleImportableNewsletters.isEmpty {
                    Section {
                        Button(isEverythingVisibleSelected
                               ? String(localized: "YouTube.ImportSubscriptions.DeselectAll", table: "Integrations")
                               : String(localized: "YouTube.ImportSubscriptions.SelectAll", table: "Integrations")) {
                            toggleSelectAll()
                        }
                    }
                }
                if !filteredNewsletters.isEmpty {
                    Section {
                        ForEach(filteredNewsletters) { newsletter in
                            newsletterRow(newsletter)
                        }
                    }
                }
            }
            .overlay {
                if filteredNewsletters.isEmpty {
                    ContentUnavailableView.search(text: trimmedSearchText)
                }
            }
            .sheetSearchable(
                text: $searchText,
                prompt: String(localized: "Tabs.Search")
            )
        }
    }

    @ViewBuilder
    private func newsletterRow(_ newsletter: MailDiscoveredNewsletter) -> some View {
        let alreadyAdded = feedManager.hasMailNewsletterFeed(newsletter)
        let isSelected = selectedFeedURLs.contains(newsletter.feedURL)
        Button {
            guard !alreadyAdded else { return }
            if isSelected {
                selectedFeedURLs.remove(newsletter.feedURL)
            } else {
                selectedFeedURLs.insert(newsletter.feedURL)
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: alreadyAdded
                      ? "checkmark.circle.fill"
                      : (isSelected ? "checkmark.circle.fill" : "circle"))
                    .foregroundStyle(alreadyAdded ? .secondary : (isSelected ? Color.accentColor : .secondary))
                    .font(.title3)

                VStack(alignment: .leading, spacing: 2) {
                    Text(newsletter.title)
                        .foregroundStyle(alreadyAdded ? .secondary : .primary)
                        .lineLimit(1)
                    if !newsletter.subtitle.isEmpty {
                        Text(newsletter.subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer()

                if alreadyAdded {
                    Text(String(localized: "YouTube.ImportSubscriptions.Added", table: "Integrations"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text(newsletter.messageCount, format: .number)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(alreadyAdded)
    }

    private func toggleSelectAll() {
        let visibleURLs = visibleImportableNewsletters.map(\.feedURL)
        if isEverythingVisibleSelected {
            selectedFeedURLs.subtract(visibleURLs)
        } else {
            selectedFeedURLs.formUnion(visibleURLs)
        }
    }

    private func scanMailbox() async {
        isLoading = true
        errorMessage = nil
        do {
            newsletters = try await MailProvider.discoverNewsletters(for: account)
            selectedFeedURLs = Set(importableNewsletters.map(\.feedURL))
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func importSelected() {
        let chosen = importableNewsletters.filter { selectedFeedURLs.contains($0.feedURL) }
        guard !chosen.isEmpty else { return }
        try? feedManager.importMailNewsletters(chosen)
        dismiss()
    }
}
