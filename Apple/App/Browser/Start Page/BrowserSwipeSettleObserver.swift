import EnhancedNavigation
import SwiftUI

struct BrowserSwipeSettleObserver: View {

    @Environment(BrowserTabStore.self) private var store
    let onSettle: () -> Void

    private var isSwiping: Bool {
        store.tabSwipeNeighbour != nil || store.isSwipingToNewTab
    }

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .onChange(of: isSwiping, initial: true) { _, isActive in
                if !isActive {
                    onSettle()
                }
            }
    }
}
