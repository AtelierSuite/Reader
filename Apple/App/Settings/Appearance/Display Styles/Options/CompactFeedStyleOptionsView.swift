import SwiftUI
import Hanami

struct CompactFeedStyleOptionsView: View {

    @AppStorage(DisplayStyleOptions.storageKey(for: .feedCompact)) private var options = DisplayStyleOptions()

    var body: some View {
        DisplayStyleTitleLinesPicker(style: .feedCompact)

        Picker(String(localized: "StyleOption.SummaryLines", table: "Articles"), selection: summaryLines) {
            Text(String(localized: "StyleOption.Hidden", table: "Articles")).tag(0)
            ForEach(1...2, id: \.self) { lines in
                Text(lines.formatted()).tag(lines)
            }
        }
        .pickerStyle(.menu)

        Picker(String(localized: "StyleOption.ThumbnailPlacement", table: "Articles"), selection: thumbnailPlacement) {
            ForEach(ThumbnailPlacementOption.allCases, id: \.self) { placement in
                Text(placement.localizedName).tag(placement)
            }
        }
        .pickerStyle(.menu)

        if options.resolvedCompactFeedThumbnailPlacement != .hidden {
            Picker(String(localized: "StyleOption.ThumbnailSize", table: "Articles"), selection: thumbnailSize) {
                ForEach(ThumbnailSizeOption.allCases, id: \.self) { size in
                    Text(size.localizedName).tag(size)
                }
            }
            .pickerStyle(.menu)
        }

        Toggle(String(localized: "StyleOption.ShowActionBar", table: "Articles"), isOn: showActionBar)
        Toggle(String(localized: "StyleOption.DimReadItems", table: "Articles"), isOn: dimReadItems)
    }

    private var summaryLines: Binding<Int> {
        Binding {
            options.resolvedSummaryLineSelection(default: 0)
        } set: { value in
            options.summaryLines = value == 0 ? nil : value
        }
    }

    private var thumbnailPlacement: Binding<ThumbnailPlacementOption> {
        Binding {
            options.resolvedCompactFeedThumbnailPlacement
        } set: { value in
            options.thumbnailPlacement = value == .trailing ? nil : value
        }
    }

    private var thumbnailSize: Binding<ThumbnailSizeOption> {
        Binding {
            options.resolvedCompactFeedThumbnailSize
        } set: { value in
            options.thumbnailSize = value == .medium ? nil : value
        }
    }

    private var showActionBar: Binding<Bool> {
        Binding {
            options.showActionBar ?? true
        } set: { value in
            options.showActionBar = value ? nil : false
        }
    }

    private var dimReadItems: Binding<Bool> {
        Binding {
            options.dimReadItems ?? false
        } set: { value in
            options.dimReadItems = value ? true : nil
        }
    }
}
