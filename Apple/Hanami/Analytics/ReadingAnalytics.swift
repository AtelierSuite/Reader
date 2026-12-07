import Foundation

public nonisolated struct ReadingAnalytics: Equatable, Sendable {
    public let range: AnalyticsTimeRange
    public let totalItems: Int
    public let totalRead: Int
    public let totalUnread: Int
    public let bookmarkedCount: Int
    public let unreadBookmarkedCount: Int
    public let readLast7Days: Int
    public let readPrevious7Days: Int
    public let readLast30Days: Int
    public let currentStreak: Int
    public let longestStreak: Int
    public let activeDaysCount: Int
    public let bestDay: AnalyticsBestDay?
    public let totalMediaDurationSeconds: Int
    public let summarizedCount: Int
    public let translatedCount: Int
    public let oldestPublishedDate: Date?
    public let feedCount: Int
    public let mutedFeedCount: Int
    public let listCount: Int
    public let dailyActivity: [AnalyticsDailyPoint]
    public let heatmapDays: [AnalyticsDailyPoint]
    public let weekdayActivity: [AnalyticsWeekdayPoint]
    public let hourlyActivity: [AnalyticsHourlyPoint]
    public let peakHour: Int?
    public let readingPersona: ReadingPersona?
    public let archetype: ReaderArchetype
    public let topReadFeeds: [AnalyticsFeedRank]
    public let topUnreadFeeds: [AnalyticsFeedRank]
    public let sectionBreakdown: [AnalyticsSectionShare]
    public let topAuthors: [AnalyticsAuthorRank]
    public let feedPulse: AnalyticsFeedPulse
    public let records: AnalyticsRecords
    public let topTopics: [AnalyticsTopicWeight]

    public var isEmpty: Bool {
        totalItems == 0 && feedCount == 0
    }

    public var readRate: Double {
        guard totalItems > 0 else { return 0 }
        return Double(totalRead) / Double(totalItems)
    }

    public var weeklyTrendPercent: Int? {
        guard readPrevious7Days > 0 else { return nil }
        let delta = Double(readLast7Days - readPrevious7Days) / Double(readPrevious7Days)
        return Int((delta * 100.0).rounded())
    }

    public var dailyAverageLast30Days: Double {
        Double(readLast30Days) / 30.0
    }

    public var busiestWeekday: AnalyticsWeekdayPoint? {
        let candidate = weekdayActivity.max { first, second in
            first.count < second.count
        }
        return (candidate?.count ?? 0) > 0 ? candidate : nil
    }

    public var estimatedBooksEquivalent: Double {
        Double(totalRead) / 150.0
    }

    public var archiveSpanDays: Int? {
        guard let oldestPublishedDate else { return nil }
        let days = Calendar.current.dateComponents([.day], from: oldestPublishedDate, to: Date()).day ?? 0
        return max(days, 1)
    }

    public var totalHourlySamples: Int {
        hourlyActivity.reduce(0) { partialResult, point in
            partialResult + point.count
        }
    }
}
