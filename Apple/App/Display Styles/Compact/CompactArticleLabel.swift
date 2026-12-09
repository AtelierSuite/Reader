import Hanami
import SwiftUI

struct CompactArticleLabel: View {

    @Environment(FeedManager.self) private var feedManager
    let article: Article
    @AppStorage(DisplayStyleOptions.storageKey(for: .compact)) private var styleOptions = DisplayStyleOptions()

    var body: some View {
        let isRead = feedManager.isRead(article)
        HStack(alignment: .top) {
            Text(article.displayTitle)
                .font(.caption)
                .fontWeight(isRead ? .regular : .medium)
                .foregroundStyle(isRead ? .secondary : .primary)
                .lineLimit(styleOptions.resolvedTitleLines(for: .compact))
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)

            if let date = article.publishedDate {
                RelativeTimeText(date: date)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
    }
}
