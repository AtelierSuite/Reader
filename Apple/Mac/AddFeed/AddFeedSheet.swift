import Hanami
import SwiftUI

struct AddFeedSheet: View {

    let feedManager: FeedManager
    @SheetDismiss private var dismiss
    @State var session: FeedDiscoverySession
    @State private var input = ""
    @State private var pendingLogin: DiscoveredFeed?
    @State private var isGeneratingWebFeed = false
    @AppStorage("Labs.PetalRecipes") private var webFeedsEnabled = false

    private var subscribedURLs: Set<String> {
        Set(feedManager.feeds.map(\.url))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(String(localized: "AddFeed.Title", table: "Feeds"))
                .font(.title2)
                .fontWeight(.bold)
            HStack {
                TextField(String(localized: "AddFeed.URLPlaceholder", table: "Feeds"), text: $input)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(search)
                Button(String(localized: "AddFeed.Search", table: "Feeds"), action: search)
                    .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty || session.isSearching)
            }
            content
                .frame(maxWidth: .infinity, minHeight: 180, maxHeight: 360)
            if let gateMessage = session.gateMessage {
                Text(gateMessage)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if webFeedsEnabled {
                    Button(String(localized: "AddFeed.Generate", table: "Petal")) { isGeneratingWebFeed = true }
                        .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                Spacer()
                Button(String(localized: "Shared.Done")) { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520)
        .sheet(item: $pendingLogin) { feed in
            Group {
                if XProvider.isFeedURL(feed.url) {
                    XLoginView()
                } else {
                    InstagramLoginView()
                }
            }
            .onDisappear {
                if session.canAdd(feed) {
                    Task { await session.add(feed, to: feedManager) }
                }
            }
        }
        .onEscape { dismiss() }
        .sheet(isPresented: $isGeneratingWebFeed) {
            PetalBuilderView(mode: .create(initialURL: BrowserAddressInput.normalizedURLString(from: input) ?? input))
                .environment(feedManager)
                .frame(minWidth: 600, minHeight: 640)
        }
        .onAppear {
            guard !session.urlString.isEmpty else { return }
            input = BrowserAddressInput.displayString(for: session.urlString)
            search()
        }
    }

    private func search() {
        let query = input
        Task { await session.search(query) }
    }

    @ViewBuilder
    private var content: some View {
        if session.isSearching {
            VStack(spacing: 10) {
                ProgressView()
                Text(String(localized: "AddFeed.Extension.Searching", table: "Feeds"))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if !session.hasSearched {
            AddFeedStarterPacksList(
                feedManager: feedManager,
                subscribedURLs: subscribedURLs
            )
        } else if session.discoveredFeeds.isEmpty {
            Text(session.errorMessage ?? "")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                Section(String(localized: "AddFeed.Section.Discovered", table: "Feeds")) {
                    ForEach(session.discoveredFeeds) { feed in
                        DiscoveredFeedRow(
                            feed: feed,
                            isSubscribed: session.addedURLs.contains(feed.url) || subscribedURLs.contains(feed.url),
                            isAdding: session.addingURLs.contains(feed.url),
                            canAdd: true
                        ) {
                            if session.canAdd(feed) {
                                Task { await session.add(feed, to: feedManager) }
                            } else {
                                pendingLogin = feed
                            }
                        }
                    }
                }
            }
            .listStyle(.inset)
        }
    }
}
