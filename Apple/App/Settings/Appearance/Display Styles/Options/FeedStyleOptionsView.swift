import SwiftUI
import Hanami

struct FeedStyleOptionsView: View {

    @AppStorage(DisplayStyleOptions.storageKey(for: .feed)) private var options = DisplayStyleOptions()

    var body: some View {
        DisplayStyleTitleLinesPicker(style: .feed)

        Picker(String(localized: "StyleOption.Body", table: "Articles"), selection: bodyMode) {
            ForEach(FeedBodyModeOption.allCases, id: \.self) { mode in
                Text(mode.localizedName).tag(mode)
            }
        }
        .pickerStyle(.menu)

        Picker(String(localized: "StyleOption.ImageHeightCap", table: "Articles"), selection: imageHeightCap) {
            Text("240 pt").tag(240)
            Text("420 pt").tag(420)
            Text(String(localized: "StyleOption.Unlimited", table: "Articles")).tag(0)
        }
        .pickerStyle(.menu)

        Picker(String(localized: "StyleOption.ImageScale", table: "Articles"), selection: imageScale) {
            ForEach(FeedImageScaleOption.allCases, id: \.self) { scale in
                Text(scale.localizedName).tag(scale)
            }
        }
        .pickerStyle(.menu)

        Picker(String(localized: "StyleOption.MediaSize", table: "Articles"), selection: mediaSize) {
            ForEach(MediaSizeOption.allCases, id: \.self) { size in
                Text(size.localizedName).tag(size)
            }
        }
        .pickerStyle(.menu)

        Toggle(String(localized: "StyleOption.ShowAvatar", table: "Articles"), isOn: showAvatar)
        Toggle(String(localized: "StyleOption.ShowActionBar", table: "Articles"), isOn: showActionBar)
        Toggle(String(localized: "StyleOption.DimReadItems", table: "Articles"), isOn: dimReadItems)
    }

    private var bodyMode: Binding<FeedBodyModeOption> {
        Binding {
            options.resolvedFeedBodyMode
        } set: { value in
            options.feedBodyMode = value == .summaryOrTitle ? nil : value
        }
    }

    private var imageHeightCap: Binding<Int> {
        Binding {
            options.resolvedFeedImageHeightCap
        } set: { value in
            options.imageHeightCap = value == 420 ? nil : value
        }
    }

    private var imageScale: Binding<FeedImageScaleOption> {
        Binding {
            options.resolvedFeedImageScale
        } set: { value in
            options.feedImageScale = value == .crop ? nil : value
        }
    }

    private var mediaSize: Binding<MediaSizeOption> {
        Binding {
            options.resolvedMediaSize
        } set: { value in
            options.mediaSize = value == .medium ? nil : value
        }
    }

    private var showAvatar: Binding<Bool> {
        Binding {
            options.showFeedIcon ?? true
        } set: { value in
            options.showFeedIcon = value ? nil : false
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
