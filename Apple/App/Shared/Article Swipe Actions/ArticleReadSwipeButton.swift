import Hanami
import SwiftUI

struct ArticleReadSwipeButton: View {

    @Environment(FeedManager.self) private var feedManager
    let article: Article
    var readSymbol = "envelope"
    var unreadSymbol = "envelope.open"

    var body: some View {
        Button {
            withAnimation(.smooth.speed(2.0)) {
                feedManager.toggleRead(article)
            }
        } label: {
            Image(systemName: feedManager.isRead(article) ? readSymbol : unreadSymbol)
        }
        .tint(.blue)
    }
}
