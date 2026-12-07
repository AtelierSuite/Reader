import Foundation

public nonisolated struct AnalyticsBestDay: Equatable, Sendable {
    public let date: Date
    public let count: Int

    public init(date: Date, count: Int) {
        self.date = date
        self.count = count
    }
}

public nonisolated struct AnalyticsDailyPoint: Identifiable, Equatable, Sendable {
    public let date: Date
    public let count: Int

    public var id: Date { date }

    public init(date: Date, count: Int) {
        self.date = date
        self.count = count
    }
}

public nonisolated struct AnalyticsWeekdayPoint: Identifiable, Equatable, Sendable {
    public let weekday: Int
    public let count: Int

    public var id: Int { weekday }

    public init(weekday: Int, count: Int) {
        self.weekday = weekday
        self.count = count
    }
}

public nonisolated struct AnalyticsHourlyPoint: Identifiable, Equatable, Sendable {
    public let hour: Int
    public let count: Int

    public var id: Int { hour }

    public init(hour: Int, count: Int) {
        self.hour = hour
        self.count = count
    }
}

public nonisolated struct AnalyticsFeedRank: Identifiable, Equatable, Sendable {
    public let feedID: Int64
    public let title: String
    public let count: Int

    public var id: Int64 { feedID }

    public init(feedID: Int64, title: String, count: Int) {
        self.feedID = feedID
        self.title = title
        self.count = count
    }
}

public nonisolated struct AnalyticsSectionShare: Identifiable, Equatable, Sendable {
    public let section: FeedSection
    public let readCount: Int
    public let feedCount: Int

    public var id: FeedSection { section }

    public init(section: FeedSection, readCount: Int, feedCount: Int) {
        self.section = section
        self.readCount = readCount
        self.feedCount = feedCount
    }
}

public nonisolated struct AnalyticsAuthorRank: Identifiable, Equatable, Sendable {
    public let name: String
    public let count: Int

    public var id: String { name }

    public init(name: String, count: Int) {
        self.name = name
        self.count = count
    }
}

public nonisolated enum ReadingPersona: String, Equatable, Sendable {
    case earlyBird
    case middayReader
    case eveningReader
    case nightOwl

    public static func from(hour: Int) -> ReadingPersona {
        switch hour {
        case 5..<12: .earlyBird
        case 12..<17: .middayReader
        case 17..<22: .eveningReader
        default: .nightOwl
        }
    }

    public var symbolName: String {
        switch self {
        case .earlyBird: "sunrise.fill"
        case .middayReader: "sun.max.fill"
        case .eveningReader: "sunset.fill"
        case .nightOwl: "moon.stars.fill"
        }
    }
}
