import SwiftUI
import Hanami

struct InboxStyleOptionsView: View {

    @AppStorage(DisplayStyleOptions.storageKey(for: .inbox)) private var options = DisplayStyleOptions()

    var body: some View {
        DisplayStyleTitleLinesPicker(style: .inbox)

        Picker(String(localized: "StyleOption.SummaryLines", table: "Articles"), selection: summaryLines) {
            Text(String(localized: "StyleOption.Hidden", table: "Articles")).tag(0)
            ForEach(1...3, id: \.self) { lines in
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

        if options.resolvedInboxThumbnailPlacement != .hidden {
            Picker(String(localized: "StyleOption.ThumbnailSize", table: "Articles"), selection: thumbnailSize) {
                ForEach(ThumbnailSizeOption.allCases, id: \.self) { size in
                    Text(size.localizedName).tag(size)
                }
            }
            .pickerStyle(.menu)
        }

        Toggle(String(localized: "StyleOption.ShowAuthor", table: "Articles"), isOn: showAuthor)
        Toggle(String(localized: "StyleOption.ShowFeedName", table: "Articles"), isOn: showFeedName)
        Toggle(String(localized: "StyleOption.SwapSwipeActions", table: "Articles"), isOn: swapSwipeActions)
    }

    private var summaryLines: Binding<Int> {
        Binding {
            options.resolvedSummaryLineSelection(default: 2)
        } set: { value in
            options.summaryLines = value == 2 ? nil : value
        }
    }

    private var thumbnailPlacement: Binding<ThumbnailPlacementOption> {
        Binding {
            options.resolvedInboxThumbnailPlacement
        } set: { value in
            options.thumbnailPlacement = value == .leading ? nil : value
        }
    }

    private var thumbnailSize: Binding<ThumbnailSizeOption> {
        Binding {
            options.resolvedInboxThumbnailSize
        } set: { value in
            options.thumbnailSize = value == .medium ? nil : value
        }
    }

    private var showAuthor: Binding<Bool> {
        Binding {
            options.showAuthor ?? true
        } set: { value in
            options.showAuthor = value ? nil : false
        }
    }

    private var showFeedName: Binding<Bool> {
        Binding {
            options.showFeedName ?? false
        } set: { value in
            options.showFeedName = value ? true : nil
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
