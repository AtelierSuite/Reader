import Foundation

public extension FeedDiscovery {

    // MARK: - RSS Suffix Probing

    /// Tries appending `.rss` to non-root URL paths.
    func probeRSSSuffix(for url: URL) async -> DiscoveredFeed? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: true) else {
            return nil
        }
        let path = components.percentEncodedPath
        guard !path.isEmpty,
              path != "/",
              !path.hasSuffix(".rss"),
              !path.hasSuffix(".xml"),
              !path.hasSuffix(".atom") else {
            return nil
        }

        let trimmedPath = path.hasSuffix("/") ? String(path.dropLast()) : path
        guard let domain = components.percentEncodedHost else { return nil }

        return await Self.probeFeedAt(domain: domain, path: "\(trimmedPath).rss")
    }

    // MARK: - Common Path Probing

    func probeCommonPaths(domain: String) async -> [DiscoveredFeed] {
        var results: [DiscoveredFeed] = []

        await withTaskGroup(of: DiscoveredFeed?.self) { group in
            for path in commonPaths {
                group.addTask {
                    await Self.probeFeedAt(domain: domain, path: path)
                }
            }

            for await result in group {
                if let feed = result {
                    results.append(feed)
                }
            }
        }

        return results
    }

    nonisolated static func probeFeedAt(domain: String, path: String) async -> DiscoveredFeed? {
        if case .feed(let discovered) = await probeFeedOutcome(domain: domain, path: path) {
            return discovered
        }
        return nil
    }

    nonisolated static func probeFeedOutcome(domain: String, path: String) async -> FeedProbeOutcome {
        guard let url = Self.probeURL(domain: domain, path: path) else { return .failed }
        return await probeFeedURL(url, fallbackTitle: domain, fallbackSiteURL: "https://\(domain)")
    }

    nonisolated static func probeDirectFeed(url: URL) async -> FeedDiscoveryResult {
        guard RedditWebFeedURL(url: url) == nil else { return FeedDiscoveryResult(feeds: []) }
        let fetchURL = RedirectDomains.redirectedURL(url)
        let outcome = await probeFeedURL(
            fetchURL,
            reportedURL: url.absoluteString,
            fallbackTitle: url.host ?? url.absoluteString,
            fallbackSiteURL: url.absoluteString
        )
        switch outcome {
        case .feed(let discovered):
            return FeedDiscoveryResult(feeds: [discovered])
        case .httpResponse(let statusCode, let contentType, let data):
            if HatenaBookmarkDialect.isUserBookmarkFeedURL(fetchURL),
               HatenaBookmarkDialect.isPrivateResponse(statusCode: statusCode, contentType: contentType, data: data) {
                return FeedDiscoveryResult(feeds: [], unavailableReason: .hatenaBookmarksPrivate)
            }
            if statusCode == 404,
               MisskeyDialect.isProfileFeedPath(fetchURL.path),
               let host = fetchURL.host?.lowercased(),
               await MisskeyDialect.isMisskeyHost(host) {
                return FeedDiscoveryResult(feeds: [], unavailableReason: .misskeyFeedsDisallowed)
            }
            if LemmyDialect.isFeedURL(fetchURL),
               let host = fetchURL.host?.lowercased(),
               await LemmyDialect.isPrivateInstance(host: host) {
                return FeedDiscoveryResult(feeds: [], unavailableReason: .lemmyInstancePrivate)
            }
            return FeedDiscoveryResult(feeds: [])
        case .failed:
            return FeedDiscoveryResult(feeds: [])
        }
    }

    nonisolated static func probeFeedURL(
        _ url: URL,
        reportedURL: String? = nil,
        fallbackTitle: String,
        fallbackSiteURL: String
    ) async -> FeedProbeOutcome {
        do {
            var request = URLRequest.sakura(url: url, timeoutInterval: 10)
            request.httpMethod = "GET"

            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else { return .failed }
            let contentType = httpResponse.value(forHTTPHeaderField: "Content-Type") ?? ""
            guard httpResponse.statusCode == 200 else {
                return .httpResponse(statusCode: httpResponse.statusCode, contentType: contentType, data: data)
            }

            let isXML = contentType.contains("xml") || contentType.contains("rss") || contentType.contains("atom")

            let looksLikeFeed: Bool = {
                guard !isXML else { return false }
                let head = String(bytes: data.prefix(4096), encoding: .isoLatin1) ?? ""
                return head.contains("<rss") || head.contains("<feed") || head.contains("<rdf:RDF")
                    || head.contains("jsonfeed.org/version/")
            }()

            if isXML || looksLikeFeed {
                let targetURL = reportedURL ?? url.absoluteString
                if let parsed = FeedParser.parse(data: data)
                    .map({ FeedDialects.refine($0, feedURL: targetURL) }) {
                    return .feed(DiscoveredFeed(
                        title: parsed.title.isEmpty ? fallbackTitle : parsed.title,
                        url: targetURL,
                        siteURL: parsed.siteURL.isEmpty ? fallbackSiteURL : parsed.siteURL
                    ))
                }
            }
            return .httpResponse(statusCode: httpResponse.statusCode, contentType: contentType, data: data)
        } catch {
            return .failed
        }
    }

    nonisolated static func probeURL(domain: String, path: String) -> URL? {
        if let url = URL(string: "https://\(domain)\(path)") {
            return url
        }
        var components = URLComponents()
        components.scheme = "https"
        components.host = domain
        components.path = path
        return components.url
    }
}
