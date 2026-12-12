import SwiftUI
import Hanami

struct GridStyleOptionsView: View {

    @AppStorage(DisplayStyleOptions.storageKey(for: .grid)) private var options = DisplayStyleOptions()

    var body: some View {
        Picker(String(localized: "StyleOption.Columns", table: "Articles"), selection: columns) {
            ForEach([GridColumnsOption.automatic, .three, .four, .five], id: \.self) { value in
                Text(value.localizedName).tag(value)
            }
        }
        .pickerStyle(.menu)

        Picker(String(localized: "StyleOption.ImageAspectRatio", table: "Articles"), selection: aspectRatio) {
            ForEach([ImageAspectRatioOption.square, .portrait], id: \.self) { ratio in
                Text(ratio.localizedName).tag(ratio)
            }
        }
        .pickerStyle(.menu)

        Picker(String(localized: "StyleOption.Spacing", table: "Articles"), selection: spacing) {
            ForEach(GridSpacingOption.allCases, id: \.self) { value in
                Text(value.localizedName).tag(value)
            }
        }
        .pickerStyle(.menu)

        Picker(String(localized: "StyleOption.ReadItems", table: "Articles"), selection: readIndicator) {
            ForEach(ReadIndicatorOption.allCases, id: \.self) { value in
                Text(value.localizedName).tag(value)
            }
        }
        .pickerStyle(.menu)

        Toggle(String(localized: "StyleOption.OverlayText", table: "Articles"), isOn: overlayText)
    }

    private var columns: Binding<GridColumnsOption> {
        Binding {
            options.resolvedColumns(default: .three)
        } set: { value in
            options.columns = value == .three ? nil : value
        }
    }

    private var aspectRatio: Binding<ImageAspectRatioOption> {
        Binding {
            options.resolvedImageAspectRatio(default: .square)
        } set: { value in
            options.imageAspectRatio = value == .square ? nil : value
        }
    }

    private var spacing: Binding<GridSpacingOption> {
        Binding {
            options.resolvedGridSpacing
        } set: { value in
            options.gridSpacing = value == .small ? nil : value
        }
    }

    private var readIndicator: Binding<ReadIndicatorOption> {
        Binding {
            options.resolvedGridReadIndicator
        } set: { value in
            options.readIndicator = value == .none ? nil : value
        }
    }

    private var overlayText: Binding<Bool> {
        Binding {
            options.overlayText ?? false
        } set: { value in
            options.overlayText = value ? true : nil
        }
    }
}
