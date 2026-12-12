#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation

public enum YouTubeSubscriptionsError: Error {
    case notSignedIn
    case requestFailed
}

/// Signed-in InnerTube calls made with the cookies of a YouTube web session.
public nonisolated enum YouTubeInnerTube {

    public static let origin = "https://www.youtube.com"
    public static var clientContext: [String: Any] {
        ["client": ["clientName": "WEB", "clientVersion": "2.20250101.00.00"]]
    }

    private static let subscriptionsBrowseID = "FEchannels"
    private static let maximumSubscriptionPages = 100
    private static let channelRendererKeys: Set<String> = ["channelRenderer", "gridChannelRenderer"]

    public static func authorizedRequest(endpoint: String, body: [String: Any], cookies: [HTTPCookie]) -> URLRequest? {
        let youtubeCookies = cookies.filter { $0.domain.lowercased().hasSuffix("youtube.com") }
        guard let sapisid = youtubeCookies.first(where: { $0.name == "SAPISID" })?.value
                ?? youtubeCookies.first(where: { $0.name == "__Secure-3PAPISID" })?.value,
              let url = URL(string: "\(origin)/youtubei/v1/\(endpoint)"),
              let httpBody = try? JSONSerialization.data(withJSONObject: body) else {
            return nil
        }

        let timestamp = Int(Date().timeIntervalSince1970)
        var authorization = ["SAPISIDHASH \(timestamp)_\(sapisidHash(sapisid, timestamp: timestamp))"]
        if let firstParty = youtubeCookies.first(where: { $0.name == "__Secure-1PAPISID" })?.value {
            authorization.append("SAPISID1PHASH \(timestamp)_\(sapisidHash(firstParty, timestamp: timestamp))")
        }
        if let thirdParty = youtubeCookies.first(where: { $0.name == "__Secure-3PAPISID" })?.value {
            authorization.append("SAPISID3PHASH \(timestamp)_\(sapisidHash(thirdParty, timestamp: timestamp))")
        }

        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue(authorization.joined(separator: " "), forHTTPHeaderField: "Authorization")
        request.setValue("0", forHTTPHeaderField: "X-Goog-AuthUser")
        request.setValue(origin, forHTTPHeaderField: "Origin")
        request.setValue("\(origin)/", forHTTPHeaderField: "Referer")
        request.setValue(origin, forHTTPHeaderField: "X-Origin")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(sakuraUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(
            youtubeCookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; "),
            forHTTPHeaderField: "Cookie"
        )
        request.httpShouldHandleCookies = false
        request.httpBody = httpBody
        return request
    }

    public static func text(_ object: Any?) -> String? {
        guard let dictionary = object as? [String: Any] else { return nil }
        if let simpleText = dictionary["simpleText"] as? String {
            let trimmed = simpleText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        if let runs = dictionary["runs"] as? [[String: Any]] {
            let combined = runs.compactMap { $0["text"] as? String }.joined()
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !combined.isEmpty { return combined }
        }
        return nil
    }

    private static func sapisidHash(_ value: String, timestamp: Int) -> String {
        Insecure.SHA1.hash(data: Data("\(timestamp) \(value) \(origin)".utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }

    // MARK: - Account

    public static func fetchAccount(cookies: [HTTPCookie]) async -> String? {
        guard let request = authorizedRequest(endpoint: "account/account_menu", body: ["context": clientContext], cookies: cookies),
              let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else {
            return nil
        }
        return parseAccountMenu(data)
    }

    private static func parseAccountMenu(_ data: Data) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let actions = root["actions"] as? [[String: Any]] else {
            return nil
        }

        for action in actions {
            guard let openPopupAction = action["openPopupAction"] as? [String: Any],
                  let popup = openPopupAction["popup"] as? [String: Any],
                  let menuRenderer = popup["multiPageMenuRenderer"] as? [String: Any],
                  let header = menuRenderer["header"] as? [String: Any],
                  let accountHeader = header["activeAccountHeaderRenderer"] as? [String: Any] else {
                continue
            }

            if let handle = text(accountHeader["channelHandle"]), !handle.isEmpty {
                return handle.hasPrefix("@") ? handle : "@\(handle)"
            }
            if let email = text(accountHeader["email"]), !email.isEmpty {
                return email
            }
            if let accountName = text(accountHeader["accountName"]), !accountName.isEmpty {
                return accountName
            }
        }
        return nil
    }

    // MARK: - Subscriptions

    public static func fetchSubscriptions(cookies: [HTTPCookie]) async throws -> [YouTubeSubscription] {
        var subscriptions: [YouTubeSubscription] = []
        var seenChannelIDs: Set<String> = []
        var continuationToken: String?

        for _ in 0..<maximumSubscriptionPages {
            var body: [String: Any] = ["context": clientContext]
            if let continuationToken {
                body["continuation"] = continuationToken
            } else {
                body["browseId"] = subscriptionsBrowseID
            }
            guard let request = authorizedRequest(endpoint: "browse", body: body, cookies: cookies) else {
                throw YouTubeSubscriptionsError.notSignedIn
            }
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let root = try? JSONSerialization.jsonObject(with: data) else {
                throw YouTubeSubscriptionsError.requestFailed
            }

            let page = SubscriptionsPage(root: root)
            for subscription in page.subscriptions where seenChannelIDs.insert(subscription.channelID).inserted {
                subscriptions.append(subscription)
            }
            guard let nextToken = page.continuationToken, nextToken != continuationToken else { break }
            continuationToken = nextToken
        }

        return subscriptions.sorted {
            $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
    }

    private struct SubscriptionsPage {

        private(set) var subscriptions: [YouTubeSubscription] = []
        private(set) var continuationToken: String?

        init(root: Any) {
            visit(root)
        }

        private mutating func visit(_ node: Any) {
            if let array = node as? [Any] {
                array.forEach { visit($0) }
                return
            }
            guard let dictionary = node as? [String: Any] else { return }
            for (key, value) in dictionary {
                if YouTubeInnerTube.channelRendererKeys.contains(key),
                   let renderer = value as? [String: Any],
                   let subscription = Self.subscription(from: renderer) {
                    subscriptions.append(subscription)
                } else if key == "continuationItemRenderer" {
                    continuationToken = Self.continuationToken(in: value) ?? continuationToken
                } else {
                    visit(value)
                }
            }
        }

        private static func continuationToken(in node: Any) -> String? {
            if let array = node as? [Any] {
                return array.lazy.compactMap { continuationToken(in: $0) }.first
            }
            guard let dictionary = node as? [String: Any] else { return nil }
            if let command = dictionary["continuationCommand"] as? [String: Any],
               let token = command["token"] as? String {
                return token
            }
            return dictionary.values.lazy.compactMap { continuationToken(in: $0) }.first
        }

        private static func subscription(from renderer: [String: Any]) -> YouTubeSubscription? {
            guard let channelID = renderer["channelId"] as? String, channelID.hasPrefix("UC") else {
                return nil
            }
            let title = YouTubeInnerTube.text(renderer["title"]) ?? channelID
            let navigationEndpoint = renderer["navigationEndpoint"] as? [String: Any]
            let browseEndpoint = navigationEndpoint?["browseEndpoint"] as? [String: Any]
            let canonicalPath = browseEndpoint?["canonicalBaseUrl"] as? String
            let handle = canonicalPath.flatMap { path in
                path.hasPrefix("/@") ? String(path.dropFirst()) : nil
            }
            return YouTubeSubscription(
                channelID: channelID, title: title, handle: handle, avatarURL: avatarURL(from: renderer)
            )
        }

        private static func avatarURL(from renderer: [String: Any]) -> URL? {
            guard let thumbnail = renderer["thumbnail"] as? [String: Any],
                  let thumbnails = thumbnail["thumbnails"] as? [[String: Any]],
                  let urlString = thumbnails.last?["url"] as? String else { return nil }
            return URL(string: urlString.hasPrefix("//") ? "https:" + urlString : urlString)
        }
    }
}
