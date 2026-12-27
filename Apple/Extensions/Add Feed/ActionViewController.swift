import SwiftUI
import UniformTypeIdentifiers
import Hanami

class ActionViewController: UIViewController {

    override func viewDidLoad() {
        super.viewDidLoad()

        let hostingController = UIHostingController(
            rootView: ActionExtensionView(
                extensionContext: extensionContext,
                onOpenURL: { [weak self] url in
                    self?.openURLInHostApp(url)
                }
            )
        )
        addChild(hostingController)
        hostingController.view.frame = view.bounds
        hostingController.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(hostingController.view)
        hostingController.didMove(toParent: self)
    }

    private func openURLInHostApp(_ url: URL) {
        var responder: UIResponder? = self
        while let current = responder {
            if let application = current as? UIApplication {
                application.open(url, options: [:]) { [weak self] _ in
                    self?.extensionContext?.completeRequest(returningItems: nil)
                }
                return
            }
            responder = current.next
        }
        extensionContext?.open(url)
        extensionContext?.completeRequest(returningItems: nil)
    }
}

@Observable
class ActionExtensionModel {
    var status: Status = .searching
    var discoveredFeeds: [DiscoveredFeed] = []
    var addedFeedIDs: Set<UUID> = []
    var duplicateFeedIDs: Set<UUID> = []
    var sharedPageURL: URL?
    var unavailableReason: FeedUnavailableReason?

    enum Status {
        case searching
        case searchingDomain(String)
        case found(Int)
        case noFeeds
        case noURL
    }
}

struct ActionExtensionView: View {

    weak var extensionContext: NSExtensionContext?
    let onOpenURL: (URL) -> Void
    @State private var model = ActionExtensionModel()

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(String(localized: "AddFeed.Title", table: "Feeds"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(role: .confirm) {
                            extensionContext?.completeRequest(
                                returningItems: extensionContext?.inputItems,
                                completionHandler: nil
                            )
                        }
                    }
                }
        }
        .task {
            await extractURLAndDiscover()
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.status {
        case .searching:
            ContentUnavailableView {
                ProgressView()
            } description: {
                Text(String(localized: "AddFeed.Extension.Searching", table: "Feeds"))
            }
        case .searchingDomain(let domain):
            ContentUnavailableView {
                ProgressView()
            } description: {
                Text(String(localized: "AddFeed.Extension.SearchingDomain \(domain)", table: "Feeds"))
            }
        case .found:
            List {
                Section {
                    ForEach(model.discoveredFeeds) { feed in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(feed.title)
                                    .lineLimit(1)
                                Text(feed.url)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                if requiresAppToAdd(feed.url) {
                                    Text(String(localized: "AddFeed.Extension.RequiresApp", table: "Feeds"))
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                            }

                            Spacer()

                            if model.addedFeedIDs.contains(feed.id) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(.green)
                            } else if model.duplicateFeedIDs.contains(feed.id) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(.secondary)
                            } else if requiresAppToAdd(feed.url) {
                                Button {
                                    openAppToAdd(feed)
                                } label: {
                                    Image(systemName: "arrow.up.forward.app.fill")
                                        .font(.title2)
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel(String(localized: "AddFeed.Extension.OpenApp", table: "Feeds"))
                            } else {
                                Button {
                                    addFeed(feed)
                                } label: {
                                    Image(systemName: "plus.circle.fill")
                                        .font(.title2)
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel(String(localized: "AddFeed.Follow", table: "Feeds"))
                            }
                        }
                    }
                } header: {
                    Text(String(localized: "AddFeed.Section.Discovered", table: "Feeds"))
                }
            }
        case .noFeeds:
            ContentUnavailableView(
                FeedDiscovery.noFeedsMessage(for: model.sharedPageURL, reason: model.unavailableReason),
                systemImage: "rectangle.on.rectangle.slash"
            )
        case .noURL:
            ContentUnavailableView(
                String(localized: "AddFeed.Extension.NoURL", table: "Feeds"),
                systemImage: "link.badge.plus"
            )
        }
    }

    private func extractURLAndDiscover() async {
        guard let extensionItems = extensionContext?.inputItems as? [NSExtensionItem] else {
            model.status = .noURL
            return
        }

        for type in [UTType.url, UTType.plainText] {
            for item in extensionItems {
                guard let attachments = item.attachments else { continue }
                for provider in attachments {
                    if type == .url, provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
                       let item = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier),
                       let url = item as? URL {
                        await discoverFeeds(from: url)
                        return
                    }

                    if type == .plainText, provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
                       let item = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier),
                       let text = item as? String,
                       let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
                       ["http", "https"].contains(url.scheme?.lowercased()), url.host != nil {
                        await discoverFeeds(from: url)
                        return
                    }
                }
            }
        }

        model.status = .noURL
    }

    private func discoverFeeds(from url: URL) async {
        model.sharedPageURL = url
        guard let host = url.host else {
            model.status = .noURL
            return
        }

        model.status = .searchingDomain(host)

        let directResult = await FeedDiscovery.probeDirectFeed(url: url)
        if !directResult.feeds.isEmpty {
            model.discoveredFeeds = directResult.feeds
            model.status = .found(directResult.feeds.count)
            return
        }
        if let reason = directResult.unavailableReason {
            model.unavailableReason = reason
            model.status = .noFeeds
            return
        }

        let pageResult = await FeedDiscovery.shared.discover(fromPageURL: url)
        if !pageResult.feeds.isEmpty {
            model.discoveredFeeds = pageResult.feeds
            model.status = .found(pageResult.feeds.count)
            return
        }
        if let reason = pageResult.unavailableReason {
            model.unavailableReason = reason
            model.status = .noFeeds
            return
        }

        let domainResult = FeedDiscovery.isSingleFeedLink(url)
            ? FeedDiscoveryResult(feeds: [])
            : await FeedDiscovery.shared.discover(forDomain: host)

        if domainResult.feeds.isEmpty {
            model.unavailableReason = domainResult.unavailableReason
            model.status = .noFeeds
        } else {
            model.discoveredFeeds = domainResult.feeds
            model.status = .found(domainResult.feeds.count)
        }
    }

    private func addFeed(_ feed: DiscoveredFeed) {
        do {
            try DatabaseManager.shared.insertFeed(
                title: feed.title,
                url: feed.url,
                siteURL: feed.siteURL
            )
            model.addedFeedIDs.insert(feed.id)
        } catch {
            model.duplicateFeedIDs.insert(feed.id)
        }
    }

    /// X and Instagram feeds need an in-app login session, and adult store feeds
    /// an in-app age check, so the user is sent to the app to add them.
    private func requiresAppToAdd(_ url: String) -> Bool {
        XProvider.isFeedURL(url) || InstagramProvider.isFeedURL(url)
            || FeedProviderRegistry.adultSite(forFeedURL: url) != nil
    }

    private func openAppToAdd(_ feed: DiscoveredFeed) {
        var components = URLComponents()
        components.scheme = "sakura"
        components.host = "addfeed"
        components.queryItems = [
            URLQueryItem(name: "url", value: model.sharedPageURL?.absoluteString ?? feed.url)
        ]
        guard let appURL = components.url else { return }
        onOpenURL(appURL)
    }
}
