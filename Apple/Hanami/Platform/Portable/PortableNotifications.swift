#if !canImport(Darwin)
import Foundation

public nonisolated enum NewContentCheckInterval: Int, CaseIterable, Sendable {
    case thirtyMinutes = 30
    case oneHour = 60
}

public nonisolated enum NewContentNotifications {

    public static let enabledKey = "Notifications.Enabled"
    public static let checkIntervalKey = "Notifications.CheckInterval"
    static let lastCheckedArticleIDKey = "Notifications.LastCheckedArticleID"

    public static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    public static var checkInterval: NewContentCheckInterval {
        NewContentCheckInterval(rawValue: UserDefaults.standard.integer(forKey: checkIntervalKey)) ?? .oneHour
    }

    public static func activeCheckIntervalMinutes(database: DatabaseManager = .shared) -> Int? {
        guard isEnabled, !((try? database.notifyingFeedIDs()) ?? []).isEmpty else { return nil }
        return checkInterval.rawValue
    }

    public static func notifyingFeedIDs(database: DatabaseManager = .shared) -> Set<Int64> {
        guard isEnabled else { return [] }
        return Set((try? database.notifyingFeedIDs()) ?? [])
    }

    public static func startTrackingIfNeeded(database: DatabaseManager = .shared) {
        guard UserDefaults.standard.object(forKey: lastCheckedArticleIDKey) == nil else { return }
        UserDefaults.standard.set(database.latestArticleID(), forKey: lastCheckedArticleIDKey)
    }

    public static func postDidChange() {}
}

/// Chooses new content to announce exactly as the Apple notifier does, then queues it for the
/// host, which shows it with the platform's own notifications.
public actor NewContentNotifier {

    public struct Announcement: Sendable {
        public let articleID: Int64
        public let feedID: Int64
        public let title: String
        public let subtitle: String?
        public let body: String
    }

    public static let shared = NewContentNotifier()

    private static let maximumPerFeed = 5
    private static let maximumPerCheck = 20
    private static let maximumContentAge: TimeInterval = 3 * 24 * 60 * 60
    private static let maximumBodyLength = 240

    private let database: DatabaseManager
    private var announcements: [Announcement] = []
    private var silencedFeedIDs: [Int64] = []

    init(database: DatabaseManager = .shared) {
        self.database = database
    }

    public func drain() -> (announcements: [Announcement], silencedFeedIDs: [Int64]) {
        defer {
            announcements.removeAll()
            silencedFeedIDs.removeAll()
        }
        return (announcements, silencedFeedIDs)
    }

    public func postNotificationsForNewContent() async {
        let defaults = UserDefaults.standard
        let latestArticleID = database.latestArticleID()
        guard let lastCheckedArticleID = (defaults.object(forKey: NewContentNotifications.lastCheckedArticleIDKey) as? NSNumber)?.int64Value else {
            NewContentNotifications.startTrackingIfNeeded(database: database)
            return
        }
        guard latestArticleID > lastCheckedArticleID else { return }
        defaults.set(latestArticleID, forKey: NewContentNotifications.lastCheckedArticleIDKey)

        let feedIDs = NewContentNotifications.notifyingFeedIDs(database: database)
        guard !feedIDs.isEmpty else { return }
        let feedsByID = Dictionary(
            ((try? database.allFeeds()) ?? []).map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        for article in newArticles(after: lastCheckedArticleID, feedIDs: Array(feedIDs)) {
            guard let feed = feedsByID[article.feedID] else { continue }
            announcements.append(Self.announcement(for: article, in: feed))
        }
    }

    public func removeDeliveredNotificationsForReadContent() async {}

    public func removeDeliveredNotifications(forFeedID feedID: Int64) async {
        silencedFeedIDs.append(feedID)
    }

    private func newArticles(after lastCheckedArticleID: Int64, feedIDs: [Int64]) -> [Article] {
        let candidates = (try? database.unreadArticles(insertedAfter: lastCheckedArticleID, feedIDs: feedIDs)) ?? []
        let rulesByFeedID = FeedManager.allFilterRules(database: database)
        let oldestAllowedDate = Date().addingTimeInterval(-Self.maximumContentAge)
        var countsByFeedID: [Int64: Int] = [:]
        var selected: [Article] = []
        for article in candidates where (article.publishedDate ?? .now) >= oldestAllowedDate {
            if let rules = rulesByFeedID[article.feedID], !FeedManager.passesRules(article, rules: rules) {
                continue
            }
            let feedCount = countsByFeedID[article.feedID, default: 0]
            guard feedCount < Self.maximumPerFeed else { continue }
            countsByFeedID[article.feedID] = feedCount + 1
            selected.append(article)
            if selected.count >= Self.maximumPerCheck { break }
        }
        return selected.reversed()
    }

    private static func announcement(for article: Article, in feed: Feed) -> Announcement {
        let title = ContentBlock.stripMarkdown(article.displayTitle)
        let summary = article.summary.map { plainText(ContentBlock.stripMarkdown($0)) }
        let isSocialPost = article.isXPostURL || article.isInstagramPostURL || article.isBlueskyPostURL
        if title.isEmpty || isSocialPost {
            let text = summary.flatMap { $0.isEmpty ? nil : $0 } ?? title
            return Announcement(articleID: article.id, feedID: feed.id, title: feed.title, subtitle: nil, body: truncated(text))
        }
        var body = summary ?? ""
        if !title.isEmpty, body.hasPrefix(title) {
            body = String(body.dropFirst(title.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return Announcement(articleID: article.id, feedID: feed.id, title: title, subtitle: feed.title, body: truncated(body))
    }

    private static func plainText(_ text: String) -> String {
        text.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func truncated(_ text: String) -> String {
        guard text.count > maximumBodyLength else { return text }
        return String(text.prefix(maximumBodyLength)) + "…"
    }
}
#endif
