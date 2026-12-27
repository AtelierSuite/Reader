import AppIntents
import Foundation
import Hanami
import WebKit

struct AddFeedFromURLIntent: AppIntent {

    static let title: LocalizedStringResource =
        LocalizedStringResource("AddFeedFromURL.Title", table: "AppIntents")

    static let description: IntentDescription = IntentDescription(
        LocalizedStringResource("AddFeedFromURL.Description", table: "AppIntents")
    )

    @Parameter(
        title: LocalizedStringResource("AddFeedFromURL.Parameter.URL", table: "AppIntents")
    )
    var url: URL

    static var parameterSummary: some ParameterSummary {
        Summary("Follow feed from \(\.$url)")
    }

    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    func perform() async throws -> some IntentResult & ReturnsValue<Bool> {
        let database = DatabaseManager.shared
        let target = url

        if database.feedExists(url: target.absoluteString) {
            return .result(value: false)
        }

        let direct = await FeedDiscovery.probeDirectFeed(url: target)
        let discovered = direct.feeds.isEmpty
            ? await FeedDiscovery.shared.discoverFeeds(fromPageURL: target) : direct.feeds
        let feedTitle: String
        let feedURL: String
        let siteURL: String

        if let candidate = discovered.first {
            guard !XProvider.isFeedURL(candidate.url) || XProvider.hasSession(),
                  !InstagramProvider.isFeedURL(candidate.url) || InstagramProvider.hasSession() else {
                return .result(value: false)
            }
            if database.feedExists(url: candidate.url) {
                return .result(value: false)
            }
            if await !hasAgeCookieIfAdult(feedURL: candidate.url) {
                return .result(value: false)
            }
            feedTitle = candidate.title
            feedURL = candidate.url
            siteURL = candidate.siteURL
        } else {
            return .result(value: false)
        }

        try await requestConfirmation(
            actionName: .add,
            dialog: IntentDialog(
                LocalizedStringResource("AddFeedFromURL.Confirm \(feedTitle)", table: "AppIntents")
            )
        )

        do {
            try database.insertFeed(title: feedTitle, url: feedURL, siteURL: siteURL)
            await OpenContent.feedManager?.loadFromDatabaseInBackground()
            return .result(value: true)
        } catch {
            return .result(value: false)
        }
    }

    @MainActor
    private func hasAgeCookieIfAdult(feedURL: String) async -> Bool {
        guard let site = FeedProviderRegistry.adultSite(forFeedURL: feedURL) else { return true }
        let name = AdultContentGate.cookie(for: site).name
        let cookies = await WKWebsiteDataStore.default().httpCookieStore.allCookies()
        return cookies.contains { $0.name == name && ($0.expiresDate ?? .distantFuture) > .now }
    }
}
