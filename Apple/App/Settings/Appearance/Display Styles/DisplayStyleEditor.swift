import SwiftUI
import Hanami

/// One page's display style: the styles it can use, their options, and a preview.
struct DisplayStyleEditor: View {

    let options: BrowserDisplayStyleOptions
    var reset: (() -> Void)?

    private var style: FeedDisplayStyle {
        options.displayStyle.wrappedValue
    }

    var body: some View {
        List {
            Section {
                DisplayStyleCarousel(selection: options.displayStyle, styles: options.availableStyles)
                if style.defaultTitleLines != nil {
                    DisplayStyleTitleLinesPicker(style: style)
                }
            }
            Section {
                DisplayStylePreview(style: style, articles: options.previewArticles)
            } header: {
                Text(String(localized: "FeedEdit.Preview.Title", table: "Feeds"))
                    .padding(.horizontal, 20)
            }
            .listSectionMargins(.horizontal, 0)
            if let reset {
                Section {
                    Button(String(localized: "Today.QuickAccess.Reset", table: "Home"), action: reset)
                }
            }
        }
        .settingsListStyle()
        .animation(.smooth.speed(2.0), value: style)
    }
}
