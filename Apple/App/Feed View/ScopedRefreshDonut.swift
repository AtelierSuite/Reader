import Hanami
import SwiftUI

/// Reads the scope's progress itself so refresh ticks redraw the donut, not the page.
struct ScopedRefreshDonut: View {

    @Environment(FeedManager.self) private var feedManager
    let scope: String

    var body: some View {
        let state = feedManager.scopedRefreshes[scope] ?? ScopedRefreshState()
        FeedRefreshProgressDonut(
            progress: state.progress,
            isStopping: state.isStopping,
            onStop: { [feedManager, scope] in feedManager.cancelScopedRefresh(scope: scope) }
        )
    }
}

private struct ScopedRefreshActivityTracker: ViewModifier {

    @Environment(FeedManager.self) private var feedManager
    let scope: String
    @Binding var isActive: Bool

    func body(content: Content) -> some View {
        content
            .onChange(of: feedManager.scopedRefreshes[scope]?.hasActiveProgress == true, initial: true) { _, active in
                isActive = active
            }
    }
}

extension View {
    func trackScopedRefreshActivity(scope: String, isActive: Binding<Bool>) -> some View {
        modifier(ScopedRefreshActivityTracker(scope: scope, isActive: isActive))
    }
}
