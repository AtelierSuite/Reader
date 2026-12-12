import SwiftUI
import Hanami

/// How many lines a title may take in one display style, on every page that uses it.
struct DisplayStyleTitleLinesPicker: View {

    let style: FeedDisplayStyle
    @AppStorage private var options: DisplayStyleOptions

    init(style: FeedDisplayStyle) {
        self.style = style
        _options = AppStorage(wrappedValue: DisplayStyleOptions(), DisplayStyleOptions.storageKey(for: style))
    }

    var body: some View {
        Picker(String(localized: "StyleOption.TitleLines", table: "Articles"), selection: titleLines) {
            ForEach(DisplayStyleOptions.titleLineChoices, id: \.self) { lines in
                Text(lines.formatted()).tag(lines)
            }
            if style.supportsUnlimitedTitleLines {
                Text(String(localized: "StyleOption.Unlimited", table: "Articles"))
                    .tag(DisplayStyleOptions.unlimitedLinesValue)
            }
        }
        .pickerStyle(.menu)
    }

    private var titleLines: Binding<Int> {
        Binding {
            options.resolvedTitleLineSelection(for: style) ?? 1
        } set: { lines in
            options.setTitleLines(lines, for: style)
        }
    }
}
