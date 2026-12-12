import SwiftUI
import Hanami

struct PhotosStyleOptionsView: View {

    @AppStorage(DisplayStyleOptions.storageKey(for: .photos)) private var options = DisplayStyleOptions()

    var body: some View {
        Picker(String(localized: "StyleOption.CaptionLength", table: "Articles"), selection: captionLines) {
            Text(String(localized: "StyleOption.Hidden", table: "Articles")).tag(0)
            Text(3.formatted()).tag(3)
            Text(5.formatted()).tag(5)
            Text(String(localized: "StyleOption.Full", table: "Articles")).tag(-1)
        }
        .pickerStyle(.menu)

        Picker(String(localized: "StyleOption.CaptionSource", table: "Articles"), selection: captionSource) {
            ForEach(CaptionSourceOption.allCases, id: \.self) { source in
                Text(source.localizedName).tag(source)
            }
        }
        .pickerStyle(.menu)

        Picker(String(localized: "StyleOption.AspectCap", table: "Articles"), selection: aspectRatio) {
            ForEach([ImageAspectRatioOption.portrait, .square, .original], id: \.self) { ratio in
                Text(ratio.localizedName).tag(ratio)
            }
        }
        .pickerStyle(.menu)

        Toggle(String(localized: "StyleOption.CardLayout", table: "Articles"), isOn: useCardLayout)
        Toggle(String(localized: "StyleOption.ShowActionBar", table: "Articles"), isOn: showActionBar)
        Toggle(String(localized: "StyleOption.ShowDate", table: "Articles"), isOn: showDate)
        Toggle(String(localized: "StyleOption.ShowUnreadDot", table: "Articles"), isOn: showUnreadDot)
    }

    private var captionLines: Binding<Int> {
        Binding {
            options.resolvedSummaryLineSelection(default: 3)
        } set: { value in
            options.summaryLines = value == 3 ? nil : value
        }
    }

    private var captionSource: Binding<CaptionSourceOption> {
        Binding {
            options.resolvedPhotosCaptionSource
        } set: { value in
            options.captionSource = value == .summaryOrTitle ? nil : value
        }
    }

    private var aspectRatio: Binding<ImageAspectRatioOption> {
        Binding {
            options.resolvedImageAspectRatio(default: .portrait)
        } set: { value in
            options.imageAspectRatio = value == .portrait ? nil : value
        }
    }

    private var useCardLayout: Binding<Bool> {
        Binding {
            options.useCardLayout ?? false
        } set: { value in
            options.useCardLayout = value ? true : nil
        }
    }

    private var showActionBar: Binding<Bool> {
        Binding {
            options.showActionBar ?? true
        } set: { value in
            options.showActionBar = value ? nil : false
        }
    }

    private var showDate: Binding<Bool> {
        Binding {
            options.showDate ?? true
        } set: { value in
            options.showDate = value ? nil : false
        }
    }

    private var showUnreadDot: Binding<Bool> {
        Binding {
            options.showUnreadDot ?? true
        } set: { value in
            options.showUnreadDot = value ? nil : false
        }
    }
}
