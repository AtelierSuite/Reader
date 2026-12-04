import Foundation
import Hanami

enum YouTubeSubscriptionsError: Error {
    case notSignedIn
    case requestFailed
}

extension YouTubeWebSession {

    private static let subscriptionsBrowseID = "FEchannels"
    private static let maximumSubscriptionPages = 100
    private static let channelRendererKeys: Set<String> = ["channelRenderer", "gridChannelRenderer"]

    static func fetchSubscriptions() async throws -> [YouTubeSubscription] {
        var subscriptions: [YouTubeSubscription] = []
        var seenChannelIDs: Set<String> = []
        var continuationToken: String?

        for _ in 0..<maximumSubscriptionPages {
            var body: [String: Any] = ["context": innerTubeClientContext]
            if let continuationToken {
                body["continuation"] = continuationToken
            } else {
                body["browseId"] = subscriptionsBrowseID
            }
            guard let request = await authorizedInnerTubeRequest(endpoint: "browse", body: body) else {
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
                if YouTubeWebSession.channelRendererKeys.contains(key),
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
            let title = YouTubeWebSession.extractYouTubeText(renderer["title"]) ?? channelID
            let navigationEndpoint = renderer["navigationEndpoint"] as? [String: Any]
            let browseEndpoint = navigationEndpoint?["browseEndpoint"] as? [String: Any]
            let canonicalPath = browseEndpoint?["canonicalBaseUrl"] as? String
            let handle = canonicalPath.flatMap { path in
                path.hasPrefix("/@") ? String(path.dropFirst()) : nil
            }
            return YouTubeSubscription(channelID: channelID, title: title, handle: handle)
        }
    }
}
