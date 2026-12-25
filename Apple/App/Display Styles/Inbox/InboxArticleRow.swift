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

    private var thumbnailDimension: CGFloat {
        CGFloat(styleOptions.resolvedInboxThumbnailSize.inboxDimension)
    }

    private var usesPortraitPoster: Bool {
        article.usesPortraitPosterLayout
            || feed?.isLetterboxdFeed == true
            || ImageAspectRatioCache.shared.isPortrait(urlString: article.imageURL)
            || ImageAspectRatioCache.shared.isConsistentlyPortrait(feedID: article.feedID)
    }

    private var thumbnailWidth: CGFloat {
        usesPortraitPoster ? round(thumbnailDimension * 0.72) : thumbnailDimension
    }

    private var thumbnailHeight: CGFloat {
        usesPortraitPoster ? round(thumbnailDimension * 1.08) : thumbnailDimension
    }

    private var thumbnailPlacement: ThumbnailPlacementOption {
        styleOptions.resolvedInboxThumbnailPlacement
    }

    private var summaryLineLimit: Int {
        styleOptions.resolvedSummaryLineSelection(default: 2)
    }

    private var showsAuthor: Bool {
        styleOptions.showAuthor ?? true
    }

    private var showsFeedName: Bool {
        styleOptions.showFeedName ?? false
    }

    var body: some View {
        let isRead = feedManager.isRead(article)
        return HStack(alignment: .center, spacing: 8) {
            UnreadDotView(isRead: isRead)
                .padding(.leading, -4)
                .padding(.top, 6)

            if thumbnailPlacement == .leading {
                thumbnailView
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
                    let rowTitle = article.filmMetadata?.filmTitle ?? article.displayTitle
                    if InlineImageMarkup.containsInlineImages(rowTitle) {
                        InlineImageText(
                            text: rowTitle,
                            lineHeight: UIFont.preferredFont(forTextStyle: .body).lineHeight,
                            isMarkdownStripped: true
                        )
                        .font(.body)
                        .fontWeight(isRead ? .regular : .semibold)
                        .lineLimit(styleOptions.resolvedTitleLines(for: .inbox))
                        .foregroundStyle(isRead ? .secondary : .primary)
                    } else {
                        Text(rowTitle)
                            .font(.body)
                            .fontWeight(isRead ? .regular : .semibold)
                            .lineLimit(styleOptions.resolvedTitleLines(for: .inbox))
                            .foregroundStyle(isRead ? .secondary : .primary)
                    }

                    if let metadata = article.filmMetadata {
                        let details = [metadata.filmYear, metadata.formattedBadges].compactMap { $0 }.joined(separator: " · ")
                        if !details.isEmpty {
                            Text(details)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    if summaryLineLimit > 0, article.hasMeaningfulSummary, let summary = article.summary {
                        SummaryText(summary: summary)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(summaryLineLimit)
                    }
                }

                metadataRow
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if thumbnailPlacement == .trailing {
                thumbnailView
            }
        }
        .task {
            if let imageURL = article.imageURL {
                ImageAspectRatioCache.shared.recordFeedImage(urlString: imageURL, feedID: article.feedID)
            }
            if let feed {
                icon = await Iconography.shared.icon(for: feed)
            }
        }
    }

    @ViewBuilder
    private var metadataRow: some View {
        HStack(spacing: 6) {
            if !isSocialFeed, showsFeedName, let feedName {
                if let icon {
                    IconImage(icon, size: 14, cornerRadius: 3, circle: isCircleIcon)
                } else if let acronymIcon {
                    IconImage(acronymIcon, size: 14, cornerRadius: 3, circle: isCircleIcon, skipInset: true)
                }
                Text(feedName)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            if !isSocialFeed, showsAuthor, let author = article.author {
                if InlineImageMarkup.containsInlineImages(author) {
                    InlineImageText(
                        text: author,
                        lineHeight: UIFont.preferredFont(forTextStyle: .caption2).lineHeight,
                        isMarkdownStripped: true
                    )
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                } else {
                    Text(author)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            if article.hasEngagementStats {
                ArticleEngagementRow(
                    score: article.score,
                    commentCount: article.commentCount,
                    font: .caption2
                )
            }
            if let date = article.publishedDate {
                RelativeTimeText(date: date)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
    }

    private var thumbnailView: some View {
        let width = thumbnailWidth
        let height = thumbnailHeight
        let iconDimension = min(width, height) * 0.625
        return Group {
            if let imageURL = article.imageURL, let url = URL(string: imageURL) {
                CachedAsyncImage(url: url, maxPixelSize: max(width, height) * 3) {
                    FeedIconPlaceholder(
                        icon: icon,
                        acronymIcon: acronymIcon,
                        feedName: feedName,
                        isCircleIcon: isCircleIcon,
                        iconSize: iconDimension,
                        cornerRadius: 8
                    )
                }
                .frame(width: width, height: height)
                .blur(radius: article.hasSpoiler ? 12 : 0)
                .clipShape(.rect(cornerRadius: 8))
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(.primary.opacity(0.2), lineWidth: 0.5)
                }
            } else if article.isExternalBookmark {
                BookmarkSiteIcon(article: article, size: thumbnailDimension, cornerRadius: 8)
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
                    iconSize: iconDimension,
                    cornerRadius: 8
                )
                .frame(width: width, height: height)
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
    }
}
