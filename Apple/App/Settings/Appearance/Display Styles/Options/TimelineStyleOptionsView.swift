import SwiftUI
import Hanami

struct TimelineStyleOptionsView: View {

    @AppStorage(DisplayStyleOptions.storageKey(for: .timeline)) private var options = DisplayStyleOptions()

    var body: some View {
        DisplayStyleTitleLinesPicker(style: .timeline)

        Picker(String(localized: "StyleOption.TimeColumn", table: "Articles"), selection: timeFormat) {
            ForEach([TimeFormatOption.relative, .clock], id: \.self) { format in
                Text(format.localizedName).tag(format)
            }
        }
        .pickerStyle(.menu)

        Picker(String(localized: "StyleOption.Grouping", table: "Articles"), selection: grouping) {
            ForEach(TimelineGroupingOption.allCases, id: \.self) { value in
                Text(value.localizedName).tag(value)
            }
        }
        .pickerStyle(.menu)

        Picker(String(localized: "StyleOption.DotColor", table: "Articles"), selection: dotColor) {
            ForEach(TimelineDotColorOption.allCases, id: \.self) { value in
                Text(value.localizedName).tag(value)
            }
        }
        .pickerStyle(.menu)

        Toggle(String(localized: "StyleOption.FeaturedFirstItem", table: "Articles"), isOn: showFeaturedFirst)
        Toggle(String(localized: "StyleOption.ShowFeedName", table: "Articles"), isOn: showFeedName)
        Toggle(String(localized: "StyleOption.ShowSummary", table: "Articles"), isOn: showSummary)
        Toggle(String(localized: "StyleOption.ShowThumbnail", table: "Articles"), isOn: showThumbnail)
    }

    private var timeFormat: Binding<TimeFormatOption> {
        Binding {
            options.resolvedTimelineTimeFormat == .clock ? .clock : .relative
        } set: { value in
            options.timeFormat = value == .relative ? nil : value
        }
    }

    private var grouping: Binding<TimelineGroupingOption> {
        Binding {
            options.resolvedTimelineGrouping
        } set: { value in
            options.timelineGrouping = value == .day ? nil : value
        }
    }

    private var dotColor: Binding<TimelineDotColorOption> {
        Binding {
            options.resolvedTimelineDotColor
        } set: { value in
            options.timelineDotColor = value == .accent ? nil : value
        }
    }

    private var showFeaturedFirst: Binding<Bool> {
        Binding {
            options.showFeaturedFirst ?? true
        } set: { value in
            options.showFeaturedFirst = value ? nil : false
        }
    }

    private var showFeedName: Binding<Bool> {
        Binding {
            options.showFeedName ?? false
        } set: { value in
            options.showFeedName = value ? true : nil
        }
    }

    private var showSummary: Binding<Bool> {
        Binding {
            (options.summaryLines ?? 0) > 0
        } set: { value in
            options.summaryLines = value ? 1 : nil
        }
    }

    private var showThumbnail: Binding<Bool> {
        Binding {
            options.showThumbnail ?? false
        } set: { value in
            options.showThumbnail = value ? true : nil
        }
    }
}
