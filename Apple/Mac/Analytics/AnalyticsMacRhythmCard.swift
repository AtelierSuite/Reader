import Charts
import Hanami
import SwiftUI

struct AnalyticsMacRhythmCard: View {

    let analytics: ReadingAnalytics

    var body: some View {
        AnalyticsMacCard(
            title: String(localized: "Rhythm.Title", table: "Analytics"),
            symbolName: "clock.fill",
            accentColor: .purple
        ) {
            VStack(alignment: .leading, spacing: 16) {
                if let persona = analytics.readingPersona, let peakHour = analytics.peakHour {
                    personaBanner(persona: persona, peakHour: peakHour)
                    hourlyChart(peakHour: peakHour)
                }

                if analytics.busiestWeekday != nil {
                    if analytics.readingPersona != nil {
                        Divider()
                    }
                    weekdaySection
                }
            }
        }
    }

    private func personaBanner(persona: ReadingPersona, peakHour: Int) -> some View {
        HStack(spacing: 12) {
            Image(systemName: persona.symbolName)
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(personaColor(persona).gradient, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(personaTitle(persona))
                    .font(.subheadline.weight(.bold))
                Text(
                    String(
                        localized: "Rhythm.PeakHour.\(AnalyticsFormatting.formattedHour(peakHour))",
                        table: "Analytics"
                    )
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
    }

    private func hourlyChart(peakHour: Int) -> some View {
        Chart(analytics.hourlyActivity) { point in
            BarMark(
                x: .value(String(localized: "Chart.Hour", table: "Analytics"), point.hour),
                y: .value(String(localized: "Chart.Read", table: "Analytics"), point.count)
            )
            .foregroundStyle(point.hour == peakHour ? Color.purple : Color.purple.opacity(0.32))
            .cornerRadius(2)
        }
        .chartXScale(domain: 0...23)
        .chartXAxis {
            AxisMarks(values: [0, 6, 12, 18, 23]) { value in
                if let hour = value.as(Int.self) {
                    AxisValueLabel {
                        Text(AnalyticsFormatting.formattedHour(hour))
                            .font(.caption2)
                    }
                }
            }
        }
        .chartYAxis(.hidden)
        .frame(height: 82)
    }

    private var weekdaySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(String(localized: "Rhythm.ByWeekday", table: "Analytics"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if let busiest = analytics.busiestWeekday {
                    Text(
                        String(
                            localized: "Rhythm.Busiest.\(AnalyticsFormatting.fullWeekdayName(for: busiest.weekday))",
                            table: "Analytics"
                        )
                    )
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                }
            }

            let busiestID = analytics.busiestWeekday?.weekday
            Chart(analytics.weekdayActivity) { point in
                BarMark(
                    x: .value(
                        String(localized: "Chart.Weekday", table: "Analytics"),
                        AnalyticsFormatting.shortWeekdaySymbol(for: point.weekday)
                    ),
                    y: .value(String(localized: "Chart.Read", table: "Analytics"), point.count)
                )
                .foregroundStyle(point.weekday == busiestID ? Color.teal : Color.teal.opacity(0.32))
                .cornerRadius(4)
            }
            .chartYAxis(.hidden)
            .frame(height: 82)
        }
    }

    private func personaTitle(_ persona: ReadingPersona) -> String {
        switch persona {
        case .earlyBird: String(localized: "Persona.EarlyBird", table: "Analytics")
        case .middayReader: String(localized: "Persona.MiddayReader", table: "Analytics")
        case .eveningReader: String(localized: "Persona.EveningReader", table: "Analytics")
        case .nightOwl: String(localized: "Persona.NightOwl", table: "Analytics")
        }
    }

    private func personaColor(_ persona: ReadingPersona) -> Color {
        switch persona {
        case .earlyBird: .orange
        case .middayReader: .yellow
        case .eveningReader: .pink
        case .nightOwl: .indigo
        }
    }
}
