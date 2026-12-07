import SwiftUI
import Hanami

/// Marks an article as read the instant its top crosses above the screen, and
/// on pages that hide read content, reports it once it has fully scrolled away.
struct MarkReadOnScrollModifier: ViewModifier {

    @Environment(FeedManager.self) private var feedManager
    @Environment(\.hideScrolledAwayContent) private var hideScrolledAwayContent
    @AppStorage("Display.ScrollMarkAsRead") private var scrollMarkAsRead: Bool = false

    let article: Article

    @State private var hasBeenVisible = false
    @State private var hasQueued = false
    @State private var hasReportedScrolledAway = false
    @State private var topAtOrBelowScreenTop = true
    @State private var rowHeight: CGFloat = 0

    @ViewBuilder
    func body(content: Content) -> some View {
        if scrollMarkAsRead || hideScrolledAwayContent != nil {
            content
                .onScrollVisibilityChange(threshold: 0.01) { isVisible in
                    if isVisible { hasBeenVisible = true }
                }
                .onGeometryChange(for: ScreenTopPosition.self) { proxy in
                    ScreenTopPosition(frame: proxy.frame(in: .global))
                } action: { position in
                    handle(position)
                }
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { height in
                    rowHeight = height
                }
        } else {
            content
        }
    }

    private func handle(_ position: ScreenTopPosition) {
        let isTopAtOrBelowScreenTop = position == .below
        if scrollMarkAsRead, !hasQueued, topAtOrBelowScreenTop, !isTopAtOrBelowScreenTop,
           hasBeenVisible, !article.isRead {
            hasQueued = true
            feedManager.markReadOnScroll(article)
        }
        if position == .above, hasBeenVisible, !hasReportedScrolledAway,
           let hideScrolledAwayContent, feedManager.isRead(article) {
            hasReportedScrolledAway = true
            hideScrolledAwayContent(article.id, rowHeight)
        }
        if topAtOrBelowScreenTop != isTopAtOrBelowScreenTop {
            topAtOrBelowScreenTop = isTopAtOrBelowScreenTop
        }
    }
}

private nonisolated enum ScreenTopPosition: Equatable {
    case below
    case crossing
    case above

    init(frame: CGRect) {
        if frame.minY >= 0 {
            self = .below
        } else if frame.maxY > 0 {
            self = .crossing
        } else {
            self = .above
        }
    }
}

extension EnvironmentValues {
    @Entry var hideScrolledAwayContent: ((Int64, CGFloat) -> Void)?
}

extension View {
    func markReadOnScroll(article: Article) -> some View {
        modifier(MarkReadOnScrollModifier(article: article))
    }
}
