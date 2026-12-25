import Hanami
import SwiftUI

struct CompactArticleLabel: View {

    @Environment(FeedManager.self) private var feedManager
    let article: Article
    @State private var icon: UIImage?
    @AppStorage(DisplayStyleOptions.storageKey(for: .compact)) private var styleOptions = DisplayStyleOptions()

    private var feed: Feed? { feedManager.feed(forArticle: article) }
    private var acronymIcon: UIImage? { feed.flatMap { AcronymIconCache.shared.icon(for: $0) } }
    private var showsFeedIcon: Bool { styleOptions.showFeedIcon ?? false }
    private var showsFeedName: Bool { styleOptions.showFeedName ?? false }
    private var showsUnreadDot: Bool { styleOptions.showUnreadDot ?? false }

    private var titleFont: Font {
        switch styleOptions.resolvedCompactTextSize {
        case .caption: .caption
        case .footnote: .footnote
        case .subheadline: .subheadline
        }
    }

    var body: some View {
        let isRead = feedManager.isRead(article)
        HStack(alignment: .top, spacing: 6) {
            if showsUnreadDot {
                UnreadDotView(isRead: isRead)
                    .padding(.top, 3)
            }

            if showsFeedIcon {
                feedIconView
                    .padding(.top, 1)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(article.displayTitle)
                    .font(titleFont)
                    .fontWeight(isRead ? .regular : .medium)
                    .foregroundStyle(isRead ? .secondary : .primary)
                    .lineLimit(styleOptions.resolvedTitleLines(for: .compact))
                    .multilineTextAlignment(.leading)

                if showsFeedName, let feedTitle = feed?.title {
                    Text(feedTitle)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }

                if article.hasEngagementStats {
                    ArticleEngagementRow(
                        score: article.score,
                        commentCount: article.commentCount,
                        font: .caption2
                    )
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let date = article.publishedDate {
                switch styleOptions.resolvedCompactTimeFormat {
                case .relative:
                    RelativeTimeText(date: date)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                case .clock:
                    Text(date.formatted(date: .omitted, time: .shortened))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                case .hidden:
                    EmptyView()
                }
            }
        }
        .task(id: showsFeedIcon) {
            guard showsFeedIcon, icon == nil, let feed else { return }
            icon = await Iconography.shared.icon(for: feed)
        }
    }

    @ViewBuilder
    private var feedIconView: some View {
        let isCircle = feed?.isCircleIcon ?? false
        if let icon {
            IconImage(icon, size: 16, cornerRadius: 3, circle: isCircle)
        } else if let acronymIcon {
            IconImage(acronymIcon, size: 16, cornerRadius: 3, circle: isCircle, skipInset: true)
        } else if let title = feed?.title {
            InitialsAvatarView(title, size: 16, circle: isCircle, cornerRadius: 3)
        } else {
            RoundedRectangle(cornerRadius: 3)
                .fill(.secondary.opacity(0.2))
                .frame(width: 16, height: 16)
        }
    }
}
