import Foundation
@preconcurrency import SQLite

public nonisolated extension DatabaseManager {

    func totalFeedCount() throws -> Int {
        try readDatabase.scalar(feeds.count)
    }

    func readingAnalytics(
        feeds feedList: [Feed],
        listCount: Int,
        range: AnalyticsTimeRange = .allTime
    ) throws -> ReadingAnalytics {
        let sinceTimestamp = range.startDate?.timeIntervalSince1970
        let overview = try loadAnalyticsOverview(sinceTimestamp: sinceTimestamp)
        let dailySummary = try loadDailyAnalytics(range: range, sinceTimestamp: sinceTimestamp)
        let feedMetrics = try loadFeedAnalytics(feeds: feedList, sinceTimestamp: sinceTimestamp)
        let hourly = try loadHourlyAnalytics(sinceTimestamp: sinceTimestamp)
        let authors = try loadTopAuthors(sinceTimestamp: sinceTimestamp)
        let feedPulse = try loadFeedPulse(feeds: feedList, sinceTimestamp: sinceTimestamp)
        let records = try loadAnalyticsRecords(feeds: feedList, sinceTimestamp: sinceTimestamp)
        let topTopics = try loadTopOpenedTopics(sinceTimestamp: sinceTimestamp)

        let mutedCount = feedList.filter(\.isMuted).count
        let persona = hourly.peakHour.map(ReadingPersona.from(hour:))
        let archetype = ReaderArchetype.resolve(
            persona: persona,
            currentStreak: dailySummary.currentStreak,
            totalRead: overview.totalRead,
            bookmarkedCount: overview.bookmarkedCount,
            sectionBreakdown: feedMetrics.sectionBreakdown
        )

        return ReadingAnalytics(
            range: range,
            totalItems: overview.totalItems,
            totalRead: overview.totalRead,
            totalUnread: overview.totalUnread,
            bookmarkedCount: overview.bookmarkedCount,
            unreadBookmarkedCount: overview.unreadBookmarkedCount,
            readLast7Days: overview.readLast7Days,
            readPrevious7Days: overview.readPrevious7Days,
            readLast30Days: overview.readLast30Days,
            currentStreak: dailySummary.currentStreak,
            longestStreak: dailySummary.longestStreak,
            activeDaysCount: dailySummary.activeDaysCount,
            bestDay: dailySummary.bestDay,
            totalMediaDurationSeconds: overview.totalMediaDurationSeconds,
            summarizedCount: overview.summarizedCount,
            translatedCount: overview.translatedCount,
            oldestPublishedDate: overview.oldestPublishedDate,
            feedCount: feedList.count,
            mutedFeedCount: mutedCount,
            listCount: listCount,
            dailyActivity: dailySummary.activityPoints,
            heatmapDays: dailySummary.heatmapDays,
            weekdayActivity: dailySummary.weekdayActivity,
            hourlyActivity: hourly.points,
            peakHour: hourly.peakHour,
            readingPersona: persona,
            archetype: archetype,
            topReadFeeds: feedMetrics.topRead,
            topUnreadFeeds: feedMetrics.topUnread,
            sectionBreakdown: feedMetrics.sectionBreakdown,
            topAuthors: authors,
            feedPulse: feedPulse,
            records: records,
            topTopics: topTopics
        )
    }
}

private nonisolated extension DatabaseManager {

    struct AnalyticsOverviewRow {
        let totalItems: Int
        let totalRead: Int
        let totalUnread: Int
        let bookmarkedCount: Int
        let unreadBookmarkedCount: Int
        let readLast7Days: Int
        let readPrevious7Days: Int
        let readLast30Days: Int
        let totalMediaDurationSeconds: Int
        let summarizedCount: Int
        let translatedCount: Int
        let oldestPublishedDate: Date?
    }

    struct DailyAnalyticsSummary {
        let currentStreak: Int
        let longestStreak: Int
        let activeDaysCount: Int
        let bestDay: AnalyticsBestDay?
        let activityPoints: [AnalyticsDailyPoint]
        let heatmapDays: [AnalyticsDailyPoint]
        let weekdayActivity: [AnalyticsWeekdayPoint]
    }

    struct FeedAnalyticsSummary {
        let topRead: [AnalyticsFeedRank]
        let topUnread: [AnalyticsFeedRank]
        let sectionBreakdown: [AnalyticsSectionShare]
    }

    struct HourlyAnalyticsSummary {
        let points: [AnalyticsHourlyPoint]
        let peakHour: Int?
    }

    func loadAnalyticsOverview(sinceTimestamp: Double?) throws -> AnalyticsOverviewRow {
        let now = Date()
        let sevenDaysAgo = now.addingTimeInterval(-7 * 86_400).timeIntervalSince1970
        let fourteenDaysAgo = now.addingTimeInterval(-14 * 86_400).timeIntervalSince1970
        let thirtyDaysAgo = now.addingTimeInterval(-30 * 86_400).timeIntervalSince1970

        let openedCondition: String
        let mediaCondition: String
        let articlesBindings: [Binding?]
        if let sinceTimestamp {
            openedCondition = "COALESCE(first_opened_at, last_accessed) >= ?"
            mediaCondition = "COALESCE(first_opened_at, last_accessed) >= ? AND duration IS NOT NULL AND duration > 0"
            articlesBindings = [sinceTimestamp, sinceTimestamp]
        } else {
            openedCondition = "COALESCE(first_opened_at, last_accessed) IS NOT NULL"
            mediaCondition = "COALESCE(first_opened_at, last_accessed) IS NOT NULL AND duration IS NOT NULL AND duration > 0"
            articlesBindings = []
        }

        let articlesSQL = """
            SELECT
                COUNT(*),
                COALESCE(SUM(CASE WHEN \(openedCondition) THEN 1 ELSE 0 END), 0),
                COALESCE(SUM(CASE WHEN is_read = 0 THEN 1 ELSE 0 END), 0),
                COALESCE(SUM(CASE WHEN is_bookmarked = 1 THEN 1 ELSE 0 END), 0),
                COALESCE(SUM(CASE WHEN is_bookmarked = 1 AND is_read = 0 THEN 1 ELSE 0 END), 0),
                COALESCE(SUM(CASE WHEN \(mediaCondition) THEN duration ELSE 0 END), 0),
                COALESCE(SUM(CASE WHEN ai_summary IS NOT NULL AND ai_summary != '' THEN 1 ELSE 0 END), 0),
                COALESCE(SUM(CASE WHEN translated_title IS NOT NULL AND translated_title != '' THEN 1 ELSE 0 END), 0),
                MIN(CASE WHEN published_date > 0 THEN published_date ELSE NULL END)
            FROM articles
            """
        let eventsSQL = """
            SELECT
                COALESCE(SUM(CASE WHEN opened_at >= ? THEN 1 ELSE 0 END), 0),
                COALESCE(SUM(CASE WHEN opened_at >= ? AND opened_at < ? THEN 1 ELSE 0 END), 0),
                COALESCE(SUM(CASE WHEN opened_at >= ? THEN 1 ELSE 0 END), 0)
            FROM reading_events
            WHERE opened_at >= ?
            """

        var readLast7Days = 0
        var readPrevious7Days = 0
        var readLast30Days = 0
        for row in try readDatabase.rows(eventsSQL, [sevenDaysAgo, fourteenDaysAgo, sevenDaysAgo, thirtyDaysAgo, thirtyDaysAgo]) {
            readLast7Days = analyticsIntValue(row[0])
            readPrevious7Days = analyticsIntValue(row[1])
            readLast30Days = analyticsIntValue(row[2])
        }

        for row in try readDatabase.rows(articlesSQL, articlesBindings) {
            let oldestTimestamp = row[8] as? Double
            return AnalyticsOverviewRow(
                totalItems: analyticsIntValue(row[0]),
                totalRead: analyticsIntValue(row[1]),
                totalUnread: analyticsIntValue(row[2]),
                bookmarkedCount: analyticsIntValue(row[3]),
                unreadBookmarkedCount: analyticsIntValue(row[4]),
                readLast7Days: readLast7Days,
                readPrevious7Days: readPrevious7Days,
                readLast30Days: readLast30Days,
                totalMediaDurationSeconds: analyticsIntValue(row[5]),
                summarizedCount: analyticsIntValue(row[6]),
                translatedCount: analyticsIntValue(row[7]),
                oldestPublishedDate: oldestTimestamp.map { Date(timeIntervalSince1970: $0) }
            )
        }
        return AnalyticsOverviewRow(
            totalItems: 0,
            totalRead: 0,
            totalUnread: 0,
            bookmarkedCount: 0,
            unreadBookmarkedCount: 0,
            readLast7Days: 0,
            readPrevious7Days: 0,
            readLast30Days: 0,
            totalMediaDurationSeconds: 0,
            summarizedCount: 0,
            translatedCount: 0,
            oldestPublishedDate: nil
        )
    }

    func loadDailyAnalytics(range: AnalyticsTimeRange, sinceTimestamp: Double?) throws -> DailyAnalyticsSummary {
        let sql = """
            SELECT date(opened_at, 'unixepoch', 'localtime') AS read_day, COUNT(*) AS day_count
            FROM reading_events
            GROUP BY read_day
            ORDER BY read_day DESC
            """
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.timeZone = .current

        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        let rangeStartDay = sinceTimestamp.map { calendar.startOfDay(for: Date(timeIntervalSince1970: $0)) }

        var countsByDay: [Date: Int] = [:]
        var orderedDays: [Date] = []
        var bestDay: AnalyticsBestDay?
        var activeDaysInRange = 0
        var weekdayTotals = Array(repeating: 0, count: 7)

        for row in try readDatabase.rows(sql) {
            guard let dayString = row[0] as? String,
                  let parsedDate = formatter.date(from: dayString) else { continue }
            let startOfDay = calendar.startOfDay(for: parsedDate)
            let dayCount = analyticsIntValue(row[1])
            countsByDay[startOfDay] = dayCount
            orderedDays.append(startOfDay)

            let isWithinRange = rangeStartDay.map { startOfDay >= $0 } ?? true
            if isWithinRange {
                activeDaysInRange += 1
                if dayCount > (bestDay?.count ?? 0) {
                    bestDay = AnalyticsBestDay(date: startOfDay, count: dayCount)
                }
                let weekdayIndex = calendar.component(.weekday, from: startOfDay) - 1
                if weekdayTotals.indices.contains(weekdayIndex) {
                    weekdayTotals[weekdayIndex] += dayCount
                }
            }
        }

        let currentStreak = computeCurrentStreak(
            orderedDays: orderedDays,
            today: today,
            yesterday: yesterday,
            calendar: calendar
        )
        let longestStreak = computeLongestStreak(orderedDays: orderedDays, calendar: calendar)

        let chartDays = range.activityChartDays
        let activityPoints: [AnalyticsDailyPoint] = (0..<chartDays).reversed().compactMap { daysBack in
            guard let targetDay = calendar.date(byAdding: .day, value: -daysBack, to: today) else { return nil }
            return AnalyticsDailyPoint(date: targetDay, count: countsByDay[targetDay] ?? 0)
        }

        let heatmapTotalDays = 84
        let heatmapDays: [AnalyticsDailyPoint] = (0..<heatmapTotalDays).reversed().compactMap { daysBack in
            guard let targetDay = calendar.date(byAdding: .day, value: -daysBack, to: today) else { return nil }
            return AnalyticsDailyPoint(date: targetDay, count: countsByDay[targetDay] ?? 0)
        }

        let firstWeekday = calendar.firstWeekday
        let weekdayOrder = (0..<7).map { offset in
            ((firstWeekday - 1 + offset) % 7) + 1
        }
        let weekdayActivity = weekdayOrder.map { weekday in
            AnalyticsWeekdayPoint(weekday: weekday, count: weekdayTotals[weekday - 1])
        }

        return DailyAnalyticsSummary(
            currentStreak: currentStreak,
            longestStreak: max(longestStreak, currentStreak),
            activeDaysCount: activeDaysInRange,
            bestDay: bestDay,
            activityPoints: activityPoints,
            heatmapDays: heatmapDays,
            weekdayActivity: weekdayActivity
        )
    }

    func computeCurrentStreak(
        orderedDays: [Date],
        today: Date,
        yesterday: Date,
        calendar: Calendar
    ) -> Int {
        guard let mostRecentDay = orderedDays.first else { return 0 }
        guard mostRecentDay == today || mostRecentDay == yesterday else { return 0 }

        var streak = 0
        var expectedDay = mostRecentDay
        for day in orderedDays {
            if day == expectedDay {
                streak += 1
                guard let previousDay = calendar.date(byAdding: .day, value: -1, to: expectedDay) else { break }
                expectedDay = previousDay
            } else if day < expectedDay {
                break
            }
        }
        return streak
    }

    func computeLongestStreak(orderedDays: [Date], calendar: Calendar) -> Int {
        guard !orderedDays.isEmpty else { return 0 }
        var longest = 1
        var running = 1
        for index in 1..<orderedDays.count {
            let previousDate = orderedDays[index - 1]
            let currentDate = orderedDays[index]
            if let expectedDate = calendar.date(byAdding: .day, value: -1, to: previousDate),
               currentDate == expectedDate {
                running += 1
                if running > longest {
                    longest = running
                }
            } else {
                running = 1
            }
        }
        return longest
    }

    func loadFeedAnalytics(feeds feedList: [Feed], sinceTimestamp: Double?) throws -> FeedAnalyticsSummary {
        let openedCondition = sinceTimestamp != nil
            ? "COALESCE(first_opened_at, last_accessed) >= ?"
            : "COALESCE(first_opened_at, last_accessed) IS NOT NULL"
        let bindings: [Binding?] = sinceTimestamp.map { [$0] } ?? []

        let sql = """
            SELECT
                feed_id,
                COALESCE(SUM(CASE WHEN \(openedCondition) THEN 1 ELSE 0 END), 0) AS read_count,
                COALESCE(SUM(CASE WHEN is_read = 0 THEN 1 ELSE 0 END), 0) AS unread_count
            FROM articles
            GROUP BY feed_id
            """
        let feedsByID = Dictionary(uniqueKeysWithValues: feedList.map { ($0.id, $0) })
        var readRanks: [AnalyticsFeedRank] = []
        var unreadRanks: [AnalyticsFeedRank] = []
        var sectionReadTotals: [FeedSection: Int] = [:]
        var sectionFeedTotals: [FeedSection: Int] = [:]

        for feed in feedList {
            sectionFeedTotals[feed.feedSection, default: 0] += 1
        }

        for row in try readDatabase.rows(sql, bindings) {
            guard let feedIDValue = row[0] as? Int64,
                  let feed = feedsByID[feedIDValue] else { continue }
            let readCount = analyticsIntValue(row[1])
            let unreadCount = analyticsIntValue(row[2])

            if readCount > 0 {
                readRanks.append(AnalyticsFeedRank(feedID: feedIDValue, title: feed.title, count: readCount))
                sectionReadTotals[feed.feedSection, default: 0] += readCount
            }
            if unreadCount > 0 {
                unreadRanks.append(AnalyticsFeedRank(feedID: feedIDValue, title: feed.title, count: unreadCount))
            }
        }

        let topRead = Array(readRanks.sorted { $0.count > $1.count }.prefix(5))
        let topUnread = Array(unreadRanks.sorted { $0.count > $1.count }.prefix(5))
        let sectionBreakdown = sectionReadTotals
            .map { section, readCount in
                AnalyticsSectionShare(
                    section: section,
                    readCount: readCount,
                    feedCount: sectionFeedTotals[section] ?? 0
                )
            }
            .sorted { $0.readCount > $1.readCount }

        return FeedAnalyticsSummary(
            topRead: topRead,
            topUnread: topUnread,
            sectionBreakdown: sectionBreakdown
        )
    }

    func loadHourlyAnalytics(sinceTimestamp: Double?) throws -> HourlyAnalyticsSummary {
        let whereClause = sinceTimestamp != nil ? "WHERE opened_at >= ?" : ""
        let bindings: [Binding?] = sinceTimestamp.map { [$0] } ?? []
        let sql = """
            SELECT CAST(strftime('%H', opened_at, 'unixepoch', 'localtime') AS INTEGER) AS hour_of_day,
                   COUNT(*) AS access_count
            FROM reading_events
            \(whereClause)
            GROUP BY hour_of_day
            """
        var countsByHour = Array(repeating: 0, count: 24)
        for row in try readDatabase.rows(sql, bindings) {
            let hour = analyticsIntValue(row[0])
            let accessCount = analyticsIntValue(row[1])
            if countsByHour.indices.contains(hour) {
                countsByHour[hour] = accessCount
            }
        }

        let points = (0..<24).map { hour in
            AnalyticsHourlyPoint(hour: hour, count: countsByHour[hour])
        }
        let peakPoint = points.max { first, second in
            first.count < second.count
        }
        let peakHour = (peakPoint?.count ?? 0) > 0 ? peakPoint?.hour : nil
        return HourlyAnalyticsSummary(points: points, peakHour: peakHour)
    }

    func loadTopAuthors(sinceTimestamp: Double?) throws -> [AnalyticsAuthorRank] {
        let openedCondition = sinceTimestamp != nil
            ? "COALESCE(first_opened_at, last_accessed) >= ?"
            : "COALESCE(first_opened_at, last_accessed) IS NOT NULL"
        let bindings: [Binding?] = sinceTimestamp.map { [$0] } ?? []
        let sql = """
            SELECT TRIM(author) AS clean_author, COUNT(*) AS author_count
            FROM articles
            WHERE \(openedCondition)
              AND author IS NOT NULL
              AND TRIM(author) != ''
            GROUP BY clean_author
            ORDER BY author_count DESC
            LIMIT 5
            """
        var authors: [AnalyticsAuthorRank] = []
        for row in try readDatabase.rows(sql, bindings) {
            guard let name = row[0] as? String, !name.isEmpty else { continue }
            authors.append(AnalyticsAuthorRank(name: name, count: analyticsIntValue(row[1])))
        }
        return authors
    }
}
