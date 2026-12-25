import Foundation

public nonisolated enum MailFeedTarget: Equatable, Hashable, Sendable {
    case list(accountID: String, listID: String)
    case sender(accountID: String, address: String)

    public var accountID: String {
        switch self {
        case .list(let accountID, _): accountID
        case .sender(let accountID, _): accountID
        }
    }

    public var feedURL: String {
        switch self {
        case .list(let accountID, let listID):
            let encoded = Self.encodeComponent(listID.lowercased())
            return "mail://\(accountID)/list/\(encoded)"
        case .sender(let accountID, let address):
            let encoded = Self.encodeComponent(address.lowercased())
            return "mail://\(accountID)/from/\(encoded)"
        }
    }

    public init?(feedURL: String) {
        guard feedURL.lowercased().hasPrefix("mail://"),
              let url = URL(string: feedURL),
              let accountID = url.host, !accountID.isEmpty else { return nil }
        let components = url.pathComponents.filter { $0 != "/" }
        guard components.count == 2 else { return nil }
        let decodedValue = components[1].removingPercentEncoding ?? components[1]
        guard !decodedValue.isEmpty else { return nil }
        switch components[0].lowercased() {
        case "list":
            self = .list(accountID: accountID, listID: decodedValue.lowercased())
        case "from":
            self = .sender(accountID: accountID, address: decodedValue.lowercased())
        default:
            return nil
        }
    }

    public func matches(_ message: ParsedMIMEMessage) -> Bool {
        switch self {
        case .list(_, let targetListID):
            return message.listID?.lowercased() == targetListID
        case .sender(_, let targetAddress):
            return message.listID == nil && message.from?.address.lowercased() == targetAddress
        }
    }

    public static func forMessage(_ message: ParsedMIMEMessage, accountID: String) -> MailFeedTarget? {
        if let listID = message.listID, !listID.isEmpty {
            return .list(accountID: accountID, listID: listID.lowercased())
        }
        if let address = message.from?.address, !address.isEmpty {
            return .sender(accountID: accountID, address: address.lowercased())
        }
        return nil
    }

    public static func messageItemURL(accountID: String, messageID: String) -> String {
        "mail://\(accountID)/msg/\(encodeComponent(messageID))"
    }

    private static func encodeComponent(_ value: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#%+")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}

public nonisolated struct MailDiscoveredNewsletter: Identifiable, Hashable, Sendable {
    public var id: String { feedURL }
    public let title: String
    public let subtitle: String
    public let feedURL: String
    public let messageCount: Int
    public let latestDate: Date?

    public init(
        title: String,
        subtitle: String,
        feedURL: String,
        messageCount: Int,
        latestDate: Date?
    ) {
        self.title = title
        self.subtitle = subtitle
        self.feedURL = feedURL
        self.messageCount = messageCount
        self.latestDate = latestDate
    }
}

public nonisolated enum MailProvider: FeedProvider {

    public static let providerID = "mail"
    public static let domains: Set<String> = []

    public static let loadRemoteImagesKey = "Mail.LoadRemoteImages"
    public static let unwrapTrackingLinksKey = "Mail.UnwrapTrackingLinks"

    public static var loadsRemoteImages: Bool {
        UserDefaults.standard.bool(forKey: loadRemoteImagesKey)
    }

    public static var unwrapsTrackingLinks: Bool {
        if UserDefaults.standard.object(forKey: unwrapTrackingLinksKey) == nil {
            return true
        }
        return UserDefaults.standard.bool(forKey: unwrapTrackingLinksKey)
    }

    public static func matchesFeedURL(_ feedURL: String) -> Bool {
        isFeedURL(feedURL)
    }

    public static func isFeedURL(_ feedURL: String) -> Bool {
        MailFeedTarget(feedURL: feedURL) != nil
    }

    public static func isMessageURL(_ urlString: String) -> Bool {
        urlString.lowercased().hasPrefix("mail://")
    }

    public static func inferredSiteURL(fromFeedURL feedURL: String) -> String? {
        guard let target = MailFeedTarget(feedURL: feedURL) else { return nil }
        switch target {
        case .list(_, let listID): return listID
        case .sender(_, let address): return address
        }
    }

    #if canImport(Network)
    public static func verifyConnection(account: MailAccount, password: String) async throws {
        let client = IMAPClient(host: account.host, port: account.port)
        defer { client.disconnect() }
        try await client.connect()
        try await client.login(username: account.username, password: password)
        _ = try await client.selectInboxReadOnly()
        await client.logout()
    }

    /// Scans recent mail headers using read-only `BODY.PEEK[HEADER.FIELDS ...]` to find newsletters
    /// carrying `List-Unsubscribe` or `List-Id` headers.
    public static func discoverNewsletters(
        for account: MailAccount,
        maxMessagesToScan: Int = 200
    ) async throws -> [MailDiscoveredNewsletter] {
        guard let credentials = MailAccountStore.shared.loadCredentials(forAccountID: account.id) else {
            throw IMAPClientError.authenticationFailed("")
        }
        let client = IMAPClient(host: credentials.account.host, port: credentials.account.port)
        defer { client.disconnect() }
        try await client.connect()
        try await client.login(username: credentials.account.username, password: credentials.password)
        _ = try await client.selectInboxReadOnly()
        let allUIDs = try await client.searchAllUIDs()
        let recentUIDs = Array(allUIDs.suffix(maxMessagesToScan))
        let headerMessages = try await client.fetchHeaders(uids: recentUIDs)
        await client.logout()
        return groupDiscoveredNewsletters(from: headerMessages.map(\.rawData), accountID: account.id)
    }
    #endif

    public static func groupDiscoveredNewsletters(
        from rawHeaderPayloads: [Data],
        accountID: String
    ) -> [MailDiscoveredNewsletter] {
        struct Bucket {
            var title: String
            var subtitle: String
            var feedURL: String
            var count: Int
            var latestDate: Date?
        }

        var buckets: [String: Bucket] = [:]
        for payload in rawHeaderPayloads {
            let parsed = MIMEMessageParser.parse(rawData: payload)
            guard parsed.isLikelyNewsletter,
                  let target = MailFeedTarget.forMessage(parsed, accountID: accountID) else {
                continue
            }
            let feedURL = target.feedURL
            let displayTitle = parsed.listName
                ?? parsed.from?.name
                ?? parsed.from?.address
                ?? parsed.listID
                ?? feedURL
            let subtitle = parsed.from?.address ?? parsed.listID ?? ""
            if var existing = buckets[feedURL] {
                existing.count += 1
                if let date = parsed.date, (existing.latestDate == nil || date > existing.latestDate!) {
                    existing.latestDate = date
                }
                if existing.title == existing.subtitle, displayTitle != subtitle {
                    existing.title = displayTitle
                }
                buckets[feedURL] = existing
            } else {
                buckets[feedURL] = Bucket(
                    title: displayTitle,
                    subtitle: subtitle,
                    feedURL: feedURL,
                    count: 1,
                    latestDate: parsed.date
                )
            }
        }

        return buckets.values
            .map { bucket in
                MailDiscoveredNewsletter(
                    title: bucket.title,
                    subtitle: bucket.subtitle,
                    feedURL: bucket.feedURL,
                    messageCount: bucket.count,
                    latestDate: bucket.latestDate
                )
            }
            .sorted { first, second in
                if first.messageCount != second.messageCount {
                    return first.messageCount > second.messageCount
                }
                return first.title.localizedCaseInsensitiveCompare(second.title) == .orderedAscending
            }
    }
}
