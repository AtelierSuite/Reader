import Hanami
import SwiftUI

struct TimelineRow: View {

    @Environment(FeedManager.self) private var feedManager
    let article: Article
    let isFirst: Bool
    let isLast: Bool
    var isFeatured = false

    var body: some View {
        let isRead = feedManager.isRead(article)
        HStack(alignment: .top, spacing: 0) {
            Group {
                if let date = article.publishedDate {
                    RelativeTimeText(date: date)
                        .font(isFeatured ? .subheadline : .caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("")
                        .font(isFeatured ? .subheadline : .caption)
                }
            }
            .frame(width: 64, alignment: .trailing)
            .padding(.top, 12)

            TimelineConnector(isFirst: isFirst, isLast: isLast, isRead: isRead)
                .frame(width: 28)

            Text(article.displayTitle)
                .font(isFeatured ? .body : .subheadline)
                .fontWeight(titleWeight(isRead: isRead))
                .foregroundStyle(isRead ? .secondary : .primary)
                .lineLimit(isFeatured ? 3 : 2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 12)
        }
    }

    private func titleWeight(isRead: Bool) -> Font.Weight {
        if isFeatured { return .semibold }
        return isRead ? .regular : .medium
    }
}
