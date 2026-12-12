import SwiftUI
import Hanami

struct MagazineStyleOptionsView: View {

    @AppStorage(DisplayStyleOptions.storageKey(for: .magazine)) private var options = DisplayStyleOptions()

    var body: some View {
        DisplayStyleTitleLinesPicker(style: .magazine)

        Picker(String(localized: "StyleOption.Columns", table: "Articles"), selection: columns) {
            ForEach([GridColumnsOption.automatic, .two, .three, .four], id: \.self) { value in
                Text(value.localizedName).tag(value)
            }
        }
        .pickerStyle(.menu)

        Picker(String(localized: "StyleOption.ImageAspectRatio", table: "Articles"), selection: imageAspectRatio) {
            ForEach([ImageAspectRatioOption.wide, .standard, .square], id: \.self) { ratio in
                Text(ratio.localizedName).tag(ratio)
            }
        }
        .pickerStyle(.menu)

        Picker(String(localized: "StyleOption.SummaryLines", table: "Articles"), selection: summaryLines) {
            Text(String(localized: "StyleOption.Hidden", table: "Articles")).tag(0)
            ForEach(1...2, id: \.self) { lines in
                Text(lines.formatted()).tag(lines)
            }
        }
        .pickerStyle(.menu)

        Toggle(String(localized: "StyleOption.OverlayText", table: "Articles"), isOn: overlayText)
        Toggle(String(localized: "StyleOption.ShowDate", table: "Articles"), isOn: showDate)
        Toggle(String(localized: "StyleOption.ShowFeedIcon", table: "Articles"), isOn: showFeedIcon)
        Toggle(String(localized: "StyleOption.ShowFeedName", table: "Articles"), isOn: showFeedName)
    }

    private var columns: Binding<GridColumnsOption> {
        Binding {
            options.resolvedColumns(default: .two)
        } set: { value in
            options.columns = value == .two ? nil : value
        }
    }

    private var imageAspectRatio: Binding<ImageAspectRatioOption> {
        Binding {
            options.resolvedImageAspectRatio(default: .standard)
        } set: { value in
            options.imageAspectRatio = value == .standard ? nil : value
        }
    }

    private var summaryLines: Binding<Int> {
        Binding {
            options.resolvedSummaryLineSelection(default: 0)
        } set: { value in
            options.summaryLines = value == 0 ? nil : value
        }
    }

    private var overlayText: Binding<Bool> {
        Binding {
            options.overlayText ?? false
        } set: { value in
            options.overlayText = value ? true : nil
        }
    }

    private var showDate: Binding<Bool> {
        Binding {
            options.showDate ?? true
        } set: { value in
            options.showDate = value ? nil : false
        }
    }

    private var showFeedIcon: Binding<Bool> {
        Binding {
            options.showFeedIcon ?? true
        } set: { value in
            options.showFeedIcon = value ? nil : false
        }
    }

    private var showFeedName: Binding<Bool> {
        Binding {
            options.showFeedName ?? false
        } set: { value in
            options.showFeedName = value ? true : nil
        }
    }
}
