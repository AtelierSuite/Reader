import SwiftUI
import Hanami

struct PodcastStyleOptionsView: View {

    @AppStorage(DisplayStyleOptions.storageKey(for: .podcast)) private var options = DisplayStyleOptions()

    var body: some View {
        Picker(String(localized: "StyleOption.SummaryLines", table: "Articles"), selection: summaryLines) {
            Text(String(localized: "StyleOption.Hidden", table: "Articles")).tag(0)
            ForEach(1...2, id: \.self) { lines in
                Text(lines.formatted()).tag(lines)
            }
        }
        .pickerStyle(.menu)

        Picker(String(localized: "StyleOption.RowTapAction", table: "Articles"), selection: tapAction) {
            ForEach(PodcastTapActionOption.allCases, id: \.self) { action in
                Text(action.localizedName).tag(action)
            }
        }
        .pickerStyle(.menu)

        Toggle(String(localized: "StyleOption.ShowArtwork", table: "Articles"), isOn: showArtwork)
        Toggle(String(localized: "StyleOption.ShowDownloadButton", table: "Articles"), isOn: showDownloadButton)
        Toggle(String(localized: "StyleOption.SwapSwipeActions", table: "Articles"), isOn: swapSwipeActions)
    }

    private var summaryLines: Binding<Int> {
        Binding {
            options.resolvedSummaryLineSelection(default: 0)
        } set: { value in
            options.summaryLines = value == 0 ? nil : value
        }
    }

    private var tapAction: Binding<PodcastTapActionOption> {
        Binding {
            options.resolvedPodcastTapAction
        } set: { value in
            options.podcastTapAction = value == .openEpisode ? nil : value
        }
    }

    private var showArtwork: Binding<Bool> {
        Binding {
            options.showThumbnail ?? true
        } set: { value in
            options.showThumbnail = value ? nil : false
        }
    }

    private var showDownloadButton: Binding<Bool> {
        Binding {
            options.showDownloadButton ?? true
        } set: { value in
            options.showDownloadButton = value ? nil : false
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
