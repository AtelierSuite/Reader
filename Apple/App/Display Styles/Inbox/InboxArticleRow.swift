import SwiftUI
import Hanami

struct InboxArticleRow: View {

    @Environment(FeedManager.self) var feedManager
    let article: Article
    @State private var icon: UIImage?
    @AppStorage(DisplayStyleOptions.storageKey(for: .inbox)) private var styleOptions = DisplayStyleOptions()

    // Read straight from the feed so the row is complete on its first layout.
    private var feed: Feed? { feedManager.feed(forArticle: article) }
    private var acronymIcon: UIImage? { feed.flatMap { AcronymIconCache.shared.icon(for: $0) } }
    private var feedName: String? { feed?.title }
    private var isSocialFeed: Bool { feed?.isSocialFeed ?? false }
    private var isCircleIcon: Bool { feed?.isCircleIcon ?? false }

    var body: some View {
        let isRead = feedManager.isRead(article)
        return HStack(alignment: .center, spacing: 8) {
            UnreadDotView(isRead: isRead)
                .padding(.leading, -4)
                .padding(.top, 6)

            Group {
                if let imageURL = article.imageURL, let url = URL(string: imageURL) {
                    CachedAsyncImage(url: url, maxPixelSize: 144) {
                        FeedIconPlaceholder(
                            icon: icon,
                            acronymIcon: acronymIcon,
                            feedName: feedName,
                            isCircleIcon: isCircleIcon,
                            iconSize: 30,
                            cornerRadius: 8
                        )
                    }
                    .frame(width: 48, height: 48)
                    .clipShape(.rect(cornerRadius: 8))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(.primary.opacity(0.2), lineWidth: 0.5)
                    }
                } else if article.isExternalBookmark {
                    BookmarkSiteIcon(article: article, size: 48, cornerRadius: 8)
                        .overlay {
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(.primary.opacity(0.2), lineWidth: 0.5)
                        }
                } else {
                    FeedIconPlaceholder(
                        icon: icon,
                        acronymIcon: acronymIcon,
                        feedName: feedName,
                        isCircleIcon: isCircleIcon,
                        iconSize: 30,
                        cornerRadius: 8
                    )
                    .frame(width: 48, height: 48)
                    .overlay {
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(.primary.opacity(0.2), lineWidth: 0.5)
                    }
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if article.isExternalBookmark {
                    ExternalSourceBadge()
                        .offset(x: 5, y: 5)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                if isSocialFeed, let feedName {
                    Text(feedName)
                        .font(.body)
                        .fontWeight(isRead ? .regular : .semibold)
                        .lineLimit(1)
                        .foregroundStyle(isRead ? .secondary : .primary)

                    Text(article.displayTitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(styleOptions.titleLines ?? 2)
                } else {
                    Text(article.displayTitle)
                        .font(.body)
                        .fontWeight(isRead ? .regular : .semibold)
                        .lineLimit(styleOptions.resolvedTitleLines(for: .inbox))
                        .foregroundStyle(isRead ? .secondary : .primary)

                    if article.hasMeaningfulSummary, let summary = article.summary {
                        SummaryText(summary: summary)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }

                HStack(spacing: 8) {
                    if !isSocialFeed, let author = article.author {
                        Text(author)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                    if let date = article.publishedDate {
                        RelativeTimeText(date: date)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task {
            if let feed {
                icon = await Iconography.shared.icon(for: feed)
            }
        }
    }
}
