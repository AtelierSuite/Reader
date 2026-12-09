import SwiftUI
import Hanami

struct DisplayStylePageDetailView: View {

    @Environment(FeedManager.self) private var feedManager
    let page: DisplayStylePage
    @State private var style: FeedDisplayStyle = .inbox
    @State private var isCustomized = false
    @State private var previewArticles: [Article] = []

    private var selection: Binding<FeedDisplayStyle> {
        Binding {
            style
        } set: { newStyle in
            style = newStyle
            isCustomized = true
            page.setStyle(newStyle, in: feedManager)
        }
    }

    var body: some View {
        let options = page.options(selection: selection, previewArticles: previewArticles, in: feedManager)
        let resetAction: (() -> Void)? = page.canReset && isCustomized ? { reset() } : nil
        DisplayStyleEditor(options: options, reset: resetAction)
        .navigationTitle(page.title)
        .toolbarTitleDisplayMode(.inline)
        .task {
            style = page.style(in: feedManager)
            isCustomized = page.isCustomized
            previewArticles = page.previewArticles(in: feedManager)
        }
    }

    private func reset() {
        page.setStyle(nil, in: feedManager)
        style = page.style(in: feedManager)
        isCustomized = false
    }
}
