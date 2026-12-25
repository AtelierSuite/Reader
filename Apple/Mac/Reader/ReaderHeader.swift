import Hanami
import SwiftUI

struct ReaderHeader: View {

    let title: String
    let feed: Feed?
    let author: String?
    let publishedDate: Date?
    var score: Int? = nil
    var commentCount: Int? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 26, weight: .bold))
                .textSelection(.enabled)
            HStack(spacing: 6) {
                if let feed {
                    Text(feed.title)
                }
                if let author, !author.isEmpty,
                   author.caseInsensitiveCompare(feed?.title ?? "") != .orderedSame {
                    Text(verbatim: "·")
                    Text(author)
                }
                if let publishedDate {
                    Text(verbatim: "·")
                    Text(publishedDate, format: .dateTime.day().month().year().hour().minute())
                }
                if score != nil || commentCount != nil {
                    Text(verbatim: "·")
                    HStack(spacing: 8) {
                        if let score {
                            HStack(spacing: 3) {
                                Image(systemName: "arrow.up")
                                Text(score, format: .number)
                            }
                            .accessibilityLabel(String(localized: "Engagement.Points \(score)", table: "Articles"))
                        }
                        if let commentCount {
                            HStack(spacing: 3) {
                                Image(systemName: "bubble.right")
                                Text(commentCount, format: .number)
                            }
                            .accessibilityLabel(String(localized: "Engagement.Comments \(commentCount)", table: "Articles"))
                        }
                    }
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            Divider()
        }
    }
}
