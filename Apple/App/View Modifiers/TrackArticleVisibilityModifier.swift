import SwiftUI
import Hanami

struct TrackArticleVisibilityModifier: ViewModifier {
    @Binding var tracker: ArticleVisibilityTracker
    let hideViewedContent: Bool
    let rawArticles: () -> [Article]

    func body(content: Content) -> some View {
        content
            .task {
                if tracker.visibleIDs == nil {
                    tracker.capture(from: rawArticles(), isEnabled: hideViewedContent)
                }
            }
            .onChange(of: hideViewedContent) { _, newValue in
                if newValue {
                    tracker.capture(from: rawArticles(), isEnabled: newValue)
                } else {
                    tracker.visibleIDs = nil
                }
            }
    }
}

extension View {
    func trackArticleVisibility(
        _ tracker: Binding<ArticleVisibilityTracker>,
        hideViewedContent: Bool,
        rawArticles: @escaping () -> [Article]
    ) -> some View {
        modifier(TrackArticleVisibilityModifier(
            tracker: tracker,
            hideViewedContent: hideViewedContent,
            rawArticles: rawArticles
        ))
    }
}
