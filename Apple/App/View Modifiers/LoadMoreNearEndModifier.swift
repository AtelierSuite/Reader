import SwiftUI
import Hanami

/// Loads the next batch while the reader is still a screen or so away from
/// the end. The geometry value carries the content height so a batch that
/// lands while still near the end triggers the next one after layout.
struct LoadMoreNearEndModifier: ViewModifier {

    let action: (() -> Void)?

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Int?.self) { geometry in
                let remaining = geometry.contentSize.height - geometry.visibleRect.maxY
                let threshold = geometry.containerSize.height * InfiniteScroll.prefetchScreens
                let contentHeight = geometry.contentSize.height
                guard remaining < threshold, contentHeight.isFinite else { return nil }
                return Int(min(max(contentHeight, 0), Double(Int.max / 2)))
            } action: { _, nearEndHeight in
                guard nearEndHeight != nil else { return }
                action?()
            }
    }
}

extension View {
    func loadsMoreNearEnd(_ action: (() -> Void)?) -> some View {
        modifier(LoadMoreNearEndModifier(action: action))
    }
}
