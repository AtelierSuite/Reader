import SwiftUI
import Hanami

struct ScrollStyleOptionsView: View {

    @AppStorage(DisplayStyleOptions.storageKey(for: .scroll)) private var options = DisplayStyleOptions()
    @AppStorage("Display.ScrollMarkAsRead") private var globalScrollMarkAsRead = false

    var body: some View {
        Picker(String(localized: "StyleOption.SummaryLines", table: "Articles"), selection: summaryLines) {
            Text(String(localized: "StyleOption.Hidden", table: "Articles")).tag(0)
            Text(3.formatted()).tag(3)
            Text(5.formatted()).tag(5)
            Text(String(localized: "StyleOption.Full", table: "Articles")).tag(-1)
        }
        .pickerStyle(.menu)

        Picker(String(localized: "StyleOption.TapAction", table: "Articles"), selection: tapAction) {
            ForEach(ScrollTapActionOption.allCases, id: \.self) { action in
                Text(action.localizedName).tag(action)
            }
        }
        .pickerStyle(.menu)

        Picker(String(localized: "StyleOption.Direction", table: "Articles"), selection: scrollDirection) {
            ForEach(ScrollDirectionOption.allCases, id: \.self) { direction in
                Text(direction.localizedName).tag(direction)
            }
        }
        .pickerStyle(.menu)

        Picker(String(localized: "StyleOption.BlurHeight", table: "Articles"), selection: blurSize) {
            ForEach(MediaSizeOption.allCases, id: \.self) { size in
                Text(size.localizedName).tag(size)
            }
        }
        .pickerStyle(.menu)

        Toggle(String(localized: "StyleOption.MarkReadOnSwipe", table: "Articles"), isOn: markReadOnSwipe)
        Toggle(String(localized: "StyleOption.SkipReadContent", table: "Articles"), isOn: skipReadContent)
        Toggle(String(localized: "StyleOption.StartExpanded", table: "Articles"), isOn: startExpanded)
        Toggle(String(localized: "StyleOption.ShowFeedName", table: "Articles"), isOn: showFeedName)
        Toggle(String(localized: "StyleOption.ShowDate", table: "Articles"), isOn: showDate)
        Toggle(String(localized: "StyleOption.ShowSideButtons", table: "Articles"), isOn: showSideButtons)
        Toggle(String(localized: "StyleOption.ShowPageCounter", table: "Articles"), isOn: showPageCounter)
    }

    private var summaryLines: Binding<Int> {
        Binding {
            options.resolvedSummaryLineSelection(default: 5)
        } set: { value in
            options.summaryLines = value == 5 ? nil : value
        }
    }

    private var tapAction: Binding<ScrollTapActionOption> {
        Binding {
            options.resolvedScrollTapAction
        } set: { value in
            options.scrollTapAction = value == .expand ? nil : value
        }
    }

    private var scrollDirection: Binding<ScrollDirectionOption> {
        Binding {
            options.resolvedScrollDirection
        } set: { value in
            options.scrollDirection = value == .vertical ? nil : value
        }
    }

    private var blurSize: Binding<MediaSizeOption> {
        Binding {
            options.resolvedMediaSize
        } set: { value in
            options.mediaSize = value == .medium ? nil : value
        }
    }

    private var markReadOnSwipe: Binding<Bool> {
        Binding {
            options.markReadOnSwipe ?? globalScrollMarkAsRead
        } set: { value in
            options.markReadOnSwipe = value == globalScrollMarkAsRead ? nil : value
        }
    }

    private var skipReadContent: Binding<Bool> {
        Binding {
            !(options.includeReadItems ?? true)
        } set: { value in
            options.includeReadItems = value ? false : nil
        }
    }

    private var startExpanded: Binding<Bool> {
        Binding {
            options.startExpanded ?? false
        } set: { value in
            options.startExpanded = value ? true : nil
        }
    }

    private var showFeedName: Binding<Bool> {
        Binding {
            options.showFeedName ?? false
        } set: { value in
            options.showFeedName = value ? true : nil
        }
    }

    private var showDate: Binding<Bool> {
        Binding {
            options.showDate ?? false
        } set: { value in
            options.showDate = value ? true : nil
        }
    }

    private var showSideButtons: Binding<Bool> {
        Binding {
            options.showActionBar ?? true
        } set: { value in
            options.showActionBar = value ? nil : false
        }
    }

    private var showPageCounter: Binding<Bool> {
        Binding {
            options.showPageCounter ?? false
        } set: { value in
            options.showPageCounter = value ? true : nil
        }
    }
}
