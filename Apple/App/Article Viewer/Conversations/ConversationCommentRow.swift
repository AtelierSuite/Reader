import SwiftUI
import Hanami

struct ConversationCommentRow: View {

    @Environment(\.openURL) private var openURL

    let comment: Comment

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Group {
                    let authorDisplay = comment.author.isEmpty
                        ? String(localized: "Conversations.UnknownAuthor", table: "Articles")
                        : comment.author
                    if InlineImageMarkup.containsInlineImages(authorDisplay) {
                        InlineImageText(
                            text: authorDisplay,
                            lineHeight: UIFont.preferredFont(forTextStyle: .subheadline).lineHeight,
                            isMarkdownStripped: true
                        )
                        .fontWeight(.semibold)
                    } else {
                        Text(authorDisplay)
                            .fontWeight(.semibold)
                    }
                    if let date = comment.createdDate {
                        Text("·")
                            .foregroundStyle(.secondary)
                        RelativeTimeText(date: date)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.subheadline)
                .lineLimit(1)
            }

            if InlineImageMarkup.containsInlineImages(comment.body) {
                InlineImageText(
                    text: comment.body,
                    lineHeight: UIFont.preferredFont(forTextStyle: .subheadline).lineHeight
                )
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                SelectableText(
                    comment.body,
                    font: .preferredFont(forTextStyle: .subheadline),
                    onLinkTap: { openURL($0) }
                )
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
