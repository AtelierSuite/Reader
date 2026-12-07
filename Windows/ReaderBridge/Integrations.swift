import Foundation
import Hanami

/// Sign-ins for the services the Mac lists under Integrations. Web sign-ins happen in the host's
/// web view, which hands its cookies over to be kept as WebKit's are on Apple platforms.
@MainActor
enum Integrations {

    static let cookieServices = ["pixiv", "substack", "instagram", "x"]

    static func provider(_ service: String) -> (any Authenticated.Type)? {
        switch service {
        case "pixiv": PixivProvider.self
        case "substack": SubstackAuth.self
        case "instagram": InstagramProvider.self
        case "x": XProvider.self
        default: nil
        }
    }

    static func status(_ service: String, in manager: FeedManager) async -> [String: Any] {
        if service == "bluesky" {
            let signedIn = BlueskyProvider.hasSession()
            return [
                "signedIn": signedIn,
                "account": signedIn ? BlueskyProvider.signedInHandle.map { "@\($0)" } ?? NSNull() : NSNull(),
                "hasFollowingFeed": manager.hasBlueskyFollowingFeed,
            ]
        }
        guard let provider = provider(service) else { return ["signedIn": false] }
        let signedIn = provider.hasSession()
        var account: String?
        if signedIn {
            account = provider.cachedSignedInAccount
            if let fetched = await fetchAccount(service) { account = fetched }
        }
        return [
            "signedIn": signedIn,
            "account": account ?? NSNull(),
            "hasFollowingFeed": service == "pixiv" ? manager.hasPixivFollowingFeed : false,
        ]
    }

    private static func fetchAccount(_ service: String) async -> String? {
        switch service {
        case "pixiv": await PixivProvider.fetchSignedInAccount()
        case "substack": await SubstackAuth.fetchSignedInAccount()
        case "instagram": await InstagramProvider.fetchSignedInAccount()
        case "x": await XProvider.fetchSignedInAccount()
        default: nil
        }
    }

    /// Keeps the service's cookies from the sign-in page; true once they make a session.
    static func saveCookies(_ service: String, _ entries: [[String: Any]]) -> Bool {
        guard let provider = provider(service) else { return false }
        let matching = cookies(entries).filter { provider.cookieDomainMatches($0.domain.lowercased()) }
        guard !matching.isEmpty else { return provider.hasSession() }
        provider.cookieStore.save(matching)
        return provider.hasSession()
    }

    static func cookies(_ entries: [[String: Any]]) -> [HTTPCookie] {
        entries.compactMap { entry -> HTTPCookie? in
            guard let name = entry["name"] as? String, let value = entry["value"] as? String,
                  let domain = entry["domain"] as? String else { return nil }
            var properties: [HTTPCookiePropertyKey: Any] = [
                .name: name, .value: value, .domain: domain, .path: entry["path"] as? String ?? "/",
            ]
            if entry["secure"] as? Bool == true { properties[.secure] = "TRUE" }
            if let expires = entry["expires"] as? Double, expires > 0 {
                properties[.expires] = Date(timeIntervalSince1970: expires)
            }
            return HTTPCookie(properties: properties)
        }
    }

    static func youTubeSubscriptions(_ entries: [[String: Any]], in manager: FeedManager) async throws -> [[String: Any]] {
        try await YouTubeInnerTube.fetchSubscriptions(cookies: cookies(entries)).map { subscription in
            [
                "channelID": subscription.channelID,
                "title": subscription.title,
                "handle": subscription.handle ?? NSNull(),
                "added": manager.hasYouTubeSubscriptionFeed(subscription),
            ]
        }
    }

    static func importYouTubeSubscriptions(_ entries: [[String: Any]], in manager: FeedManager) throws -> Int {
        try manager.importYouTubeSubscriptions(entries.compactMap { entry in
            guard let channelID = entry["channelID"] as? String else { return nil }
            return YouTubeSubscription(channelID: channelID, title: entry["title"] as? String ?? channelID, handle: entry["handle"] as? String)
        })
    }

    static func signOut(_ service: String) async {
        if service == "bluesky" {
            await BlueskyProvider.clearSession()
        } else {
            await provider(service)?.clearSession()
        }
    }
}
