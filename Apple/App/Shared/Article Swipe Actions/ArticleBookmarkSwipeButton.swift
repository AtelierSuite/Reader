import Hanami
import SwiftUI

struct ArticleBookmarkSwipeButton: View {

    @Environment(FeedManager.self) private var feedManager
    let article: Article

    var body: some View {
        Button {
            withAnimation(.smooth.speed(2.0)) {
                feedManager.toggleBookmark(article)
            }
        } label: {
            Image(systemName: feedManager.isBookmarked(article) ? "bookmark.slash" : "bookmark")
        }
        .tint(.orange)
    }
}
