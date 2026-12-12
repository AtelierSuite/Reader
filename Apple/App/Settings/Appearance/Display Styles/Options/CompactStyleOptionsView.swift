import SwiftUI
import Hanami

struct CompactStyleOptionsView: View {

    @AppStorage(DisplayStyleOptions.storageKey(for: .compact)) private var options = DisplayStyleOptions()

    var body: some View {
        DisplayStyleTitleLinesPicker(style: .compact)

        Picker(String(localized: "StyleOption.TextSize", table: "Articles"), selection: textSize) {
            ForEach(CompactTextSizeOption.allCases, id: \.self) { size in
                Text(size.localizedName).tag(size)
            }
        }
        .pickerStyle(.menu)

        Picker(String(localized: "StyleOption.Density", table: "Articles"), selection: rowDensity) {
            ForEach(RowDensityOption.allCases, id: \.self) { density in
                Text(density.localizedName).tag(density)
            }
        }
        .pickerStyle(.menu)

        Picker(String(localized: "StyleOption.Date", table: "Articles"), selection: timeFormat) {
            ForEach(TimeFormatOption.allCases, id: \.self) { format in
                Text(format.localizedName).tag(format)
            }
        }
        .pickerStyle(.menu)

        Toggle(String(localized: "StyleOption.ShowFeedIcon", table: "Articles"), isOn: showFeedIcon)
        Toggle(String(localized: "StyleOption.ShowFeedName", table: "Articles"), isOn: showFeedName)
        Toggle(String(localized: "StyleOption.ShowUnreadDot", table: "Articles"), isOn: showUnreadDot)
        Toggle(String(localized: "StyleOption.SwapSwipeActions", table: "Articles"), isOn: swapSwipeActions)
    }

    private var textSize: Binding<CompactTextSizeOption> {
        Binding {
            options.resolvedCompactTextSize
        } set: { value in
            options.textSize = value == .caption ? nil : value
        }
    }

    private var rowDensity: Binding<RowDensityOption> {
        Binding {
            options.resolvedCompactRowDensity
        } set: { value in
            options.rowDensity = value == .standard ? nil : value
        }
    }

    private var timeFormat: Binding<TimeFormatOption> {
        Binding {
            options.resolvedCompactTimeFormat
        } set: { value in
            options.timeFormat = value == .relative ? nil : value
        }
    }

    private var showFeedIcon: Binding<Bool> {
        Binding {
            options.showFeedIcon ?? false
        } set: { value in
            options.showFeedIcon = value ? true : nil
        }
    }

    private var showFeedName: Binding<Bool> {
        Binding {
            options.showFeedName ?? false
        } set: { value in
            options.showFeedName = value ? true : nil
        }
    }

    private var showUnreadDot: Binding<Bool> {
        Binding {
            options.showUnreadDot ?? false
        } set: { value in
            options.showUnreadDot = value ? true : nil
        }
    }

    private var swapSwipeActions: Binding<Bool> {
        Binding {
            options.swapSwipeActions ?? false
        } set: { value in
            options.swapSwipeActions = value ? true : nil
        }
    }
}
