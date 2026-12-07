import Charts
import SwiftUI
import Hanami

struct AnalyticsActivityChartCard: View {

    let analytics: ReadingAnalytics

    @State private var selectedDate: Date?

    private var selectedPoint: AnalyticsDailyPoint? {
        guard let selectedDate else { return nil }
        let calendar = Calendar.current
        return analytics.dailyActivity.first { point in
            calendar.isDate(point.date, inSameDayAs: selectedDate)
        }
    }

    var body: some View {
        AnalyticsCard(
            title: activityTitle,
            symbolName: "chart.bar.fill",
            accentColor: .accentColor
        ) {
            if let selectedPoint {
                Text("\(selectedPoint.date.formatted(.dateTime.month(.abbreviated).day())) · \(selectedPoint.count.formatted())")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.accentColor.opacity(0.14), in: Capsule())
                    .contentTransition(.numericText())
            } else {
                let average = AnalyticsFormatting.formattedDailyAverage(analytics.dailyAverageLast30Days)
                Text(String(localized: "Overview.PerDay.\(average)", table: "Analytics"))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.fill.secondary, in: Capsule())
            }
        } content: {
            Chart(analytics.dailyActivity) { point in
                let isSelected = selectedPoint?.date == point.date
                BarMark(
                    x: .value(String(localized: "Chart.Date", table: "Analytics"), point.date, unit: .day),
                    y: .value(String(localized: "Chart.Read", table: "Analytics"), point.count)
                )
                .foregroundStyle(
                    selectedPoint == nil || isSelected
                        ? AnyShapeStyle(Color.accentColor.gradient)
                        : AnyShapeStyle(Color.accentColor.opacity(0.3))
                )
                .cornerRadius(4)
            }
            .chartXSelection(value: $selectedDate)
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: axisStride)) { _ in
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                        .font(.caption2)
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { _ in
                    AxisGridLine()
                    AxisValueLabel()
                        .font(.caption2)
                }
            }
            .frame(height: 150)

            if analytics.bestDay != nil || analytics.activeDaysCount > 0 {
                Divider()
                HStack(spacing: 16) {
                    if let bestDay = analytics.bestDay {
                        HStack(spacing: 6) {
                            Image(systemName: "trophy.fill")
                                .font(.caption)
                                .foregroundStyle(.yellow)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(String(localized: "Activity.BestDay", table: "Analytics"))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text("\(bestDay.count.formatted()) · \(bestDay.date.formatted(date: .abbreviated, time: .omitted))")
                                    .font(.caption.weight(.semibold))
                                    .monospacedDigit()
                            }
                        }
                    }

                    Spacer(minLength: 8)

                    if analytics.activeDaysCount > 0 {
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(String(localized: "Activity.ActiveDays", table: "Analytics"))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(analytics.activeDaysCount.formatted())
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                        }
                    }
                }
            }
        }
    }

    private var axisStride: Int {
        switch analytics.range {
        case .last7Days: 2
        case .last30Days: 6
        case .lastYear, .allTime: 3
        }
    }

    private var activityTitle: String {
        switch analytics.range {
        case .last7Days: String(localized: "Overview.ThisWeek", table: "Analytics")
        case .last30Days: String(localized: "Activity.Last30Days", table: "Analytics")
        case .lastYear, .allTime: String(localized: "Activity.Title", table: "Analytics")
        }
    }
}
