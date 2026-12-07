import Foundation

public nonisolated enum AnalyticsTimeRange: String, CaseIterable, Identifiable, Sendable {
    case last7Days
    case last30Days
    case lastYear
    case allTime

    public var id: String { rawValue }

    public var startDate: Date? {
        let now = Date()
        let calendar = Calendar.current
        switch self {
        case .last7Days:
            return calendar.date(byAdding: .day, value: -7, to: now)
        case .last30Days:
            return calendar.date(byAdding: .day, value: -30, to: now)
        case .lastYear:
            return calendar.date(byAdding: .year, value: -1, to: now)
        case .allTime:
            return nil
        }
    }

    public var activityChartDays: Int {
        switch self {
        case .last7Days: 7
        case .last30Days: 30
        case .lastYear, .allTime: 14
        }
    }
}
