import Foundation

nonisolated struct SuggestedFeedsData: Codable, Sendable {
    let feeds: [SuggestedRegion]
}

nonisolated struct SuggestedRegion: Codable, Sendable {
    let countryCode: String
    let region: String
    let topics: [SuggestedTopic]
}

nonisolated struct SuggestedTopic: Codable, Sendable {
    let title: String
    let sites: [SuggestedSite]

    var starterPackSites: [SuggestedSite] {
        let marked = sites.filter(\.isStarterPack)
        return marked.isEmpty ? Array(sites.prefix(5)) : marked
    }
}

nonisolated struct SuggestedSite: Codable, Sendable {
    let title: String
    let feedUrl: String
    let starterPack: Bool?

    var isStarterPack: Bool {
        starterPack ?? false
    }
}

enum SuggestedFeedsLoader {
    static func load() -> SuggestedFeedsData? {
        guard let url = Bundle.main.url(forResource: "Feeds", withExtension: "json"),
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        return try? JSONDecoder().decode(SuggestedFeedsData.self, from: data)
    }

    static func topicsForCurrentRegion() -> [SuggestedTopic] {
        guard let feedsData = load() else { return [] }

        let currentCountryCode = Locale.current.region?.identifier ?? ""

        let universalRegion = feedsData.feeds.first { $0.countryCode == "universal" }
        let localRegion = feedsData.feeds.first { $0.countryCode == currentCountryCode }

        var topicMap: [String: [SuggestedSite]] = [:]
        var topicOrder: [String] = []

        if let universal = universalRegion {
            for topic in universal.topics {
                topicMap[topic.title] = topic.sites
                topicOrder.append(topic.title)
            }
        }

        if let local = localRegion {
            for topic in local.topics {
                if var existing = topicMap[topic.title] {
                    existing.append(contentsOf: topic.sites)
                    topicMap[topic.title] = existing
                } else {
                    topicMap[topic.title] = topic.sites
                    topicOrder.append(topic.title)
                }
            }
        }

        return topicOrder.compactMap { title in
            guard let sites = topicMap[title] else { return nil }
            var deduplicated: [SuggestedSite] = []
            var seenURLs: Set<String> = []
            for site in sites where seenURLs.insert(site.feedUrl).inserted {
                deduplicated.append(site)
            }
            let sorted = deduplicated.sorted {
                $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }
            return SuggestedTopic(title: title, sites: sorted)
        }
    }
}
