import Hanami
import SwiftUI

/// Reads read state itself so a change redraws this cell, not the whole grid.
struct ContentGridCell: View {

    let article: Article
    let style: FeedDisplayStyle
    let feedManager: FeedManager
    let actions: TodayActions
    let onAppear: () -> Void

    var body: some View {
        Button {
            actions.open(.article(article.id))
        } label: {
            if style == .cards || style == .scroll {
                ContentImmersiveTile(
                    article: article,
                    feed: feedManager.feedsByID[article.feedID],
                    isRead: feedManager.isRead(article),
                    style: style
                )
            } else {
                ContentGridItem(
                    article: article,
                    feedTitle: feedManager.feedsByID[article.feedID]?.title,
                    isRead: feedManager.isRead(article),
                    style: style
                )
            }
        }
        .buttonStyle(.plain)
        .contextMenu {
            ContentContextMenu(article: article, feedManager: feedManager, actions: actions)
        }
        .markReadOnScroll(article: article)
        .onAppear(perform: onAppear)
    }
}
