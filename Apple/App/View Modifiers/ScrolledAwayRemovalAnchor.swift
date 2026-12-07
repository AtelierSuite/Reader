import SwiftUI
import UIKit

/// Keeps the visible rows still when rows above them are removed. Neither
/// `List` nor `ScrollView` anchor on deletions above the viewport, so the
/// offset is pulled back by the removed row's height in the same update.
@MainActor
final class ScrolledAwayRemovalAnchor {

    private weak var scrollView: UIScrollView?
    private var contentSizeObservation: NSKeyValueObservation?
    private var lastContentHeight: CGFloat = 0
    private var uncorrectedRemovalHeight: CGFloat = 0
    private var rowPadding: CGFloat = 0

    func attach(to scrollView: UIScrollView) {
        guard self.scrollView !== scrollView else { return }
        self.scrollView = scrollView
        lastContentHeight = scrollView.contentSize.height
        contentSizeObservation = scrollView.observe(\.contentSize, options: [.new]) { [weak self] scrollView, change in
            guard let newSize = change.newValue else { return }
            MainActor.assumeIsolated {
                self?.contentHeightDidChange(in: scrollView, to: newSize.height)
            }
        }
    }

    /// Pulls the offset back by the removed row's height in the same update
    /// that removes it, then settles any difference once the list re-measures.
    func compensateRemovalAbove(height: CGFloat) {
        guard let scrollView, height > 0 else { return }
        let paddedHeight = height + rowPadding
        uncorrectedRemovalHeight += paddedHeight
        shiftOffset(of: scrollView, by: -paddedHeight)
    }

    private func contentHeightDidChange(in scrollView: UIScrollView, to newHeight: CGFloat) {
        let shrink = lastContentHeight - newHeight
        lastContentHeight = newHeight
        guard uncorrectedRemovalHeight > 0.5 else {
            uncorrectedRemovalHeight = 0
            return
        }
        guard shrink > 0 else { return }
        let residual = shrink - uncorrectedRemovalHeight
        uncorrectedRemovalHeight = max(0, uncorrectedRemovalHeight - shrink)
        if abs(residual) < 20 {
            rowPadding = max(0, rowPadding + residual)
            if residual > 0 { shiftOffset(of: scrollView, by: -residual) }
        }
    }

    private func shiftOffset(of scrollView: UIScrollView, by delta: CGFloat) {
        let minimumOffset = -scrollView.adjustedContentInset.top
        scrollView.contentOffset.y = max(minimumOffset, scrollView.contentOffset.y + delta)
    }
}

extension EnvironmentValues {
    @Entry var scrolledAwayRemovalAnchor: ScrolledAwayRemovalAnchor?
}

private struct EnclosingScrollViewLocator: UIViewRepresentable {

    let onLocate: (UIScrollView) -> Void

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        DispatchQueue.main.async {
            if let scrollView = Self.largestScrollView(near: uiView) {
                onLocate(scrollView)
            }
        }
    }

    private static func largestScrollView(near view: UIView) -> UIScrollView? {
        var ancestor = view.superview
        while let current = ancestor {
            let candidates = scrollViews(in: current).filter { $0.bounds.height > 0 }
            if let largest = candidates.max(by: { $0.bounds.height * $0.bounds.width < $1.bounds.height * $1.bounds.width }) {
                return largest
            }
            ancestor = current.superview
        }
        return nil
    }

    private static func scrollViews(in view: UIView) -> [UIScrollView] {
        var found: [UIScrollView] = []
        for subview in view.subviews {
            if let scrollView = subview as? UIScrollView, scrollView.alwaysBounceVertical || scrollView.contentSize.height > scrollView.bounds.height {
                found.append(scrollView)
            } else {
                found += scrollViews(in: subview)
            }
        }
        return found
    }
}

private struct AnchorsRemovalsAboveModifier: ViewModifier {

    @Environment(\.scrolledAwayRemovalAnchor) private var anchor

    func body(content: Content) -> some View {
        if let anchor {
            content.background {
                EnclosingScrollViewLocator { anchor.attach(to: $0) }
            }
        } else {
            content
        }
    }
}

extension View {
    func anchorsRemovalsAbove() -> some View {
        modifier(AnchorsRemovalsAboveModifier())
    }
}
