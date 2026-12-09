import SwiftUI
import Hanami

/// The page's own content in a style, shown but not usable.
struct DisplayStylePreview: View {

    let style: FeedDisplayStyle
    let articles: [Article]

    var body: some View {
        Group {
            if articles.isEmpty {
                Text(String(localized: "DisplayStyles.Preview.Empty", table: "Settings"))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                DisplayStyleContentView(
                    style: style,
                    articles: articles,
                    onLoadMore: nil,
                    onRefresh: nil,
                    usesStackLayout: true
                )
                .id(style)
                .allowsHitTesting(false)
            }
        }
        .frame(height: 420)
        .clipped()
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .accessibilityHidden(true)
    }
}
