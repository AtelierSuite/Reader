import Foundation

public nonisolated struct AnalyticsFeedEngagement: Identifiable, Equatable, Sendable {
    public let feedID: Int64
    public let title: String
    public let openedCount: Int
    public let publishedCount: Int

    public var id: Int64 { feedID }

    public var openRate: Double {
        guard publishedCount > 0 else { return 0 }
        return min(1.0, Double(openedCount) / Double(publishedCount))
    }

    public init(feedID: Int64, title: String, openedCount: Int, publishedCount: Int) {
        self.feedID = feedID
        self.title = title
        self.openedCount = openedCount
        self.publishedCount = publishedCount
    }
}

public nonisolated struct AnalyticsQuietFeed: Identifiable, Equatable, Sendable {
    public let feedID: Int64
    public let title: String
    public let lastPublishedDate: Date
    public let silentDays: Int

    public var id: Int64 { feedID }

    public init(feedID: Int64, title: String, lastPublishedDate: Date, silentDays: Int) {
        self.feedID = feedID
        self.title = title
        self.lastPublishedDate = lastPublishedDate
        self.silentDays = silentDays
    }
}

public nonisolated struct AnalyticsFeedPulse: Equatable, Sendable {
    public let cantMissFeeds: [AnalyticsFeedEngagement]
    public let noiseMakers: [AnalyticsFeedEngagement]
    public let quietFeeds: [AnalyticsQuietFeed]

    public var isEmpty: Bool {
        cantMissFeeds.isEmpty && noiseMakers.isEmpty && quietFeeds.isEmpty
    }

    public init(
        cantMissFeeds: [AnalyticsFeedEngagement],
        noiseMakers: [AnalyticsFeedEngagement],
        quietFeeds: [AnalyticsQuietFeed]
    ) {
        self.cantMissFeeds = cantMissFeeds
        self.noiseMakers = noiseMakers
        self.quietFeeds = quietFeeds
    }
}

public nonisolated struct AnalyticsFastestClick: Equatable, Sendable {
    public let articleID: Int64
    public let title: String
    public let feedTitle: String
    public let delaySeconds: Int

    public init(articleID: Int64, title: String, feedTitle: String, delaySeconds: Int) {
        self.articleID = articleID
        self.title = title
        self.feedTitle = feedTitle
        self.delaySeconds = delaySeconds
    }
}

public nonisolated struct AnalyticsRereadRecord: Equatable, Sendable {
    public let articleID: Int64
    public let title: String
    public let feedTitle: String
    public let openCount: Int

    public init(articleID: Int64, title: String, feedTitle: String, openCount: Int) {
        self.articleID = articleID
        self.title = title
        self.feedTitle = feedTitle
        self.openCount = openCount
    }
}

public nonisolated struct AnalyticsThrowbackRecord: Equatable, Sendable {
    public let articleID: Int64
    public let title: String
    public let feedTitle: String
    public let ageDays: Int

    public init(articleID: Int64, title: String, feedTitle: String, ageDays: Int) {
        self.articleID = articleID
        self.title = title
        self.feedTitle = feedTitle
        self.ageDays = ageDays
    }
}

public nonisolated enum ReadingMood: String, Equatable, Sendable {
    case upbeat
    case balanced
    case intense

    public var symbolName: String {
        switch self {
        case .upbeat: "sun.max.fill"
        case .balanced: "scale.3d"
        case .intense: "bolt.fill"
        }
    }
}

public nonisolated struct AnalyticsRecords: Equatable, Sendable {
    public let fastestClick: AnalyticsFastestClick?
    public let mostReread: AnalyticsRereadRecord?
    public let deepestThrowback: AnalyticsThrowbackRecord?
    public let readingMood: ReadingMood?

    public var isEmpty: Bool {
        fastestClick == nil && mostReread == nil && deepestThrowback == nil && readingMood == nil
    }

    public init(
        fastestClick: AnalyticsFastestClick?,
        mostReread: AnalyticsRereadRecord?,
        deepestThrowback: AnalyticsThrowbackRecord?,
        readingMood: ReadingMood?
    ) {
        self.fastestClick = fastestClick
        self.mostReread = mostReread
        self.deepestThrowback = deepestThrowback
        self.readingMood = readingMood
    }
}

public nonisolated struct AnalyticsTopicWeight: Identifiable, Equatable, Sendable {
    public let name: String
    public let count: Int
    public let isPerson: Bool

    public var id: String { name.lowercased() }

    public init(name: String, count: Int, isPerson: Bool) {
        self.name = name
        self.count = count
        self.isPerson = isPerson
    }
}

public nonisolated enum ReaderArchetype: String, Equatable, Sendable {
    case dawnNewsHound
    case midnightDeepDiver
    case podcastCommuter
    case videoExplorer
    case selectiveCurator
    case streakChampion
    case eveningUnwinder
    case avidReader

    public var symbolName: String {
        switch self {
        case .dawnNewsHound: "sunrise.fill"
        case .midnightDeepDiver: "moon.stars.fill"
        case .podcastCommuter: "headphones"
        case .videoExplorer: "play.rectangle.fill"
        case .selectiveCurator: "bookmark.fill"
        case .streakChampion: "flame.fill"
        case .eveningUnwinder: "sunset.fill"
        case .avidReader: "sparkles"
        }
    }

    public var assetName: String {
        "archetype.\(rawValue)"
    }

    public static func resolve(
        persona: ReadingPersona?,
        currentStreak: Int,
        totalRead: Int,
        bookmarkedCount: Int,
        sectionBreakdown: [AnalyticsSectionShare]
    ) -> ReaderArchetype {
        let totalSectionReads = sectionBreakdown.reduce(0) { partialResult, share in
            partialResult + share.readCount
        }
        if totalSectionReads > 0 {
            let podcastReads = sectionBreakdown
                .first { $0.section == .podcasts }?.readCount ?? 0
            if Double(podcastReads) / Double(totalSectionReads) >= 0.25 {
                return .podcastCommuter
            }
            let videoReads = sectionBreakdown
                .filter { $0.section == .youtube || $0.section == .vimeo || $0.section == .niconico }
                .reduce(0) { partialResult, share in partialResult + share.readCount }
            if Double(videoReads) / Double(totalSectionReads) >= 0.25 {
                return .videoExplorer
            }
        }
        if currentStreak >= 14 {
            return .streakChampion
        }
        if totalRead >= 20, Double(bookmarkedCount) / Double(totalRead) >= 0.18 {
            return .selectiveCurator
        }
        switch persona {
        case .earlyBird: return .dawnNewsHound
        case .nightOwl: return .midnightDeepDiver
        case .eveningReader: return .eveningUnwinder
        case .middayReader, nil: return .avidReader
        }
    }
}
