import Hanami
import SwiftUI

/// Reads the unread count itself so a count change redraws the dot, not the whole cell.
struct FeedUnreadDot: View {

    @Environment(FeedManager.self) private var feedManager
    let feed: Feed

    var body: some View {
        if feedManager.unreadCount(for: feed) > 0 {
            Circle()
                .fill(.blue.gradient)
                .frame(width: 12, height: 12)
                .overlay {
                    Circle().strokeBorder(.blue, lineWidth: 0.5)
                }
                .offset(
                    x: feed.isCircleIcon ? 0 : 4,
                    y: feed.isCircleIcon ? 0 : -4
                )
        }
    }
}
