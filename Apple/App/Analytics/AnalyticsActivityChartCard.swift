import Charts
import SwiftUI
import Hanami

struct AnalyticsActivityChartCard: View {

    let analytics: ReadingAnalytics

    var body: some View {
        AnalyticsCard(
            title: String(localized: "Activity.Title", table: "Analytics"),
            symbolName: "chart.bar.fill",
            accentColor: .accentColor
        ) {
            let average = AnalyticsFormatting.formattedDailyAverage(analytics.dailyAverageLast30Days)
            Text(String(localized: "Overview.PerDay.\(average)", table: "Analytics"))
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.fill.secondary, in: Capsule())
        } content: {
            Chart(analytics.dailyActivity) { point in
                BarMark(
                    x: .value(String(localized: "Chart.Date", table: "Analytics"), point.date, unit: .day),
                    y: .value(String(localized: "Chart.Read", table: "Analytics"), point.count)
                )
                .foregroundStyle(Color.accentColor.gradient)
                .cornerRadius(4)
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: 3)) { value in
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                        .font(.caption2)
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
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
}
