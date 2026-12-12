import SwiftUI
import Hanami

struct MasonryStyleOptionsView: View {

    @AppStorage(DisplayStyleOptions.storageKey(for: .masonry)) private var options = DisplayStyleOptions()

    var body: some View {
        DisplayStyleTitleLinesPicker(style: .masonry)

        Picker(String(localized: "StyleOption.Columns", table: "Articles"), selection: columns) {
            ForEach([GridColumnsOption.automatic, .two, .three, .four], id: \.self) { value in
                Text(value.localizedName).tag(value)
            }
        }
        .pickerStyle(.menu)

        Picker(String(localized: "StyleOption.ImageShape", table: "Articles"), selection: imageShape) {
            ForEach(MasonryImageShapeOption.allCases, id: \.self) { shape in
                Text(shape.localizedName).tag(shape)
            }
        }
        .pickerStyle(.menu)

        Toggle(String(localized: "StyleOption.OverlayText", table: "Articles"), isOn: overlayText)
        Toggle(String(localized: "StyleOption.ShowDate", table: "Articles"), isOn: showDate)
        Toggle(String(localized: "StyleOption.ShowFeedIcon", table: "Articles"), isOn: showFeedIcon)
    }

    private var columns: Binding<GridColumnsOption> {
        Binding {
            options.resolvedColumns(default: .two)
        } set: { value in
            options.columns = value == .two ? nil : value
        }
    }

    private var imageShape: Binding<MasonryImageShapeOption> {
        Binding {
            options.resolvedMasonryImageShape
        } set: { value in
            options.masonryImageShape = value == .natural ? nil : value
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
            options.showDate ?? false
        } set: { value in
            options.showDate = value ? true : nil
        }
    }

    private var showFeedIcon: Binding<Bool> {
        Binding {
            options.showFeedIcon ?? true
        } set: { value in
            options.showFeedIcon = value ? nil : false
        }
    }
}
