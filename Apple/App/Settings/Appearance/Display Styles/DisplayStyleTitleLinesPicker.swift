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
        Picker(selection: titleLines) {
            ForEach(DisplayStyleOptions.titleLineChoices, id: \.self) { lines in
                Text(lines.formatted()).tag(lines)
            }
        } label: {
            Label(String(localized: "StyleOption.TitleLines", table: "Articles"),
                  systemImage: "text.line.first.and.arrowtriangle.forward")
        }
        .pickerStyle(.menu)
    }

    private var titleLines: Binding<Int> {
        Binding {
            options.resolvedTitleLines(for: style) ?? 1
        } set: { lines in
            options.setTitleLines(lines, for: style)
        }
    }
}
