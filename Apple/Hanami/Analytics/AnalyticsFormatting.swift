import Foundation

public nonisolated enum AnalyticsFormatting {

    public static func formattedHour(_ hour: Int) -> String {
        var components = DateComponents()
        components.hour = hour
        components.minute = 0
        guard let date = Calendar.current.date(from: components) else {
            return "\(hour):00"
        }
        return date.formatted(.dateTime.hour())
    }

    public static func shortWeekdaySymbol(for weekday: Int) -> String {
        let symbols = Calendar.current.shortWeekdaySymbols
        let index = weekday - 1
        guard symbols.indices.contains(index) else { return "" }
        return symbols[index]
    }

    public static func fullWeekdayName(for weekday: Int) -> String {
        let symbols = Calendar.current.weekdaySymbols
        let index = weekday - 1
        guard symbols.indices.contains(index) else { return "" }
        return symbols[index]
    }

    public static func formattedDuration(seconds: Int) -> String {
        #if canImport(Darwin)
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .abbreviated
        formatter.allowedUnits = seconds >= 3600 ? [.hour, .minute] : [.minute]
        formatter.maximumUnitCount = 2
        return formatter.string(from: TimeInterval(seconds)) ?? "\(seconds / 60)m"
        #else
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        if hours > 0 {
            return minutes > 0 ? "\(hours)h \(minutes)m" : "\(hours)h"
        }
        return "\(minutes)m"
        #endif
    }

    public static func formattedRate(_ rate: Double) -> String {
        rate.formatted(.percent.precision(.fractionLength(0)))
    }

    public static func formattedDailyAverage(_ average: Double) -> String {
        if average >= 10 {
            return Int(average.rounded()).formatted()
        }
        return average.formatted(.number.precision(.fractionLength(1)))
    }

    public static func formattedBooks(_ books: Double) -> String {
        if books >= 10 {
            return Int(books.rounded()).formatted()
        }
        return books.formatted(.number.precision(.fractionLength(1)))
    }

    public static func formattedShortDelay(seconds: Int) -> String {
        #if canImport(Darwin)
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .abbreviated
        if seconds < 60 {
            formatter.allowedUnits = [.second]
        } else if seconds < 3600 {
            formatter.allowedUnits = [.minute, .second]
        } else {
            formatter.allowedUnits = [.hour, .minute]
        }
        formatter.maximumUnitCount = 2
        return formatter.string(from: TimeInterval(seconds)) ?? "\(seconds)s"
        #else
        if seconds < 60 {
            return "\(seconds)s"
        }
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        let remainingSeconds = seconds % 60
        if hours > 0 {
            return minutes > 0 ? "\(hours)h \(minutes)m" : "\(hours)h"
        }
        return remainingSeconds > 0 ? "\(minutes)m \(remainingSeconds)s" : "\(minutes)m"
        #endif
    }
}
