import SwiftUI
import Hanami

struct VideoStyleOptionsView: View {

    @AppStorage(DisplayStyleOptions.storageKey(for: .video)) private var options = DisplayStyleOptions()

    var body: some View {
        DisplayStyleTitleLinesPicker(style: .video)

        Picker(String(localized: "StyleOption.Layout", table: "Articles"), selection: videoLayout) {
            ForEach(VideoLayoutOption.allCases, id: \.self) { layout in
                Text(layout.localizedName).tag(layout)
            }
        }
        .pickerStyle(.menu)

        Toggle(String(localized: "StyleOption.ShowAvatar", table: "Articles"), isOn: showAvatar)
        Toggle(String(localized: "StyleOption.ShowDurationBadge", table: "Articles"), isOn: showDurationBadge)
    }

    private var videoLayout: Binding<VideoLayoutOption> {
        Binding {
            options.resolvedVideoLayout
        } set: { value in
            options.videoLayout = value == .edgeToEdge ? nil : value
        }
    }

    private var showAvatar: Binding<Bool> {
        Binding {
            options.showFeedIcon ?? true
        } set: { value in
            options.showFeedIcon = value ? nil : false
        }
    }

    private var showDurationBadge: Binding<Bool> {
        Binding {
            options.showDurationBadge ?? true
        } set: { value in
            options.showDurationBadge = value ? nil : false
        }
    }
}
