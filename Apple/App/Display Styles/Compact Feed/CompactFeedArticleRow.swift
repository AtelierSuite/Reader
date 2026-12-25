import SwiftUI
import Hanami

struct CompactFeedArticleRow: View {

    @Environment(FeedManager.self) var feedManager
    @Environment(\.navigateToFeed) var navigateToFeed
    let article: Article
    @State private var icon: UIImage?
    @AppStorage(DisplayStyleOptions.storageKey(for: .feedCompact)) private var styleOptions = DisplayStyleOptions()

    private var thumbnailDimension: CGFloat {
        CGFloat(styleOptions.resolvedCompactFeedThumbnailSize.compactFeedDimension)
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
        styleOptions.resolvedCompactFeedThumbnailPlacement
    }

    private var summaryLineLimit: Int {
        styleOptions.resolvedSummaryLineSelection(default: 0)
    }

    private var showsActionBar: Bool {
        styleOptions.showActionBar ?? true
    }

    private var dimsReadItems: Bool {
        styleOptions.dimReadItems ?? false
    }

    // Read straight from the feed so the row is complete on its first layout.
    private var feed: Feed? { feedManager.feed(forArticle: article) }
    private var contentAuthor: ContentAuthor? { feed?.contentAuthor(of: article) }
    private var feedName: String? {
        if let contentAuthor { return contentAuthor.name }
        if let feed { return feed.title }
        return article.isExternalBookmark ? BookmarkSite.name(of: article) : nil
    }
    private var acronymIcon: UIImage? {
        guard let feed, contentAuthor == nil else { return nil }
        return AcronymIconCache.shared.icon(for: feed)
    }
    private var skipIconInset: Bool {
        guard let feed else { return false }
        return feed.isVideoFeed || feed.isXFeed || feed.isInstagramFeed
    }
    private var isCircleIcon: Bool { feed?.isCircleIcon ?? false }
    private var showsPlayBadge: Bool {
        guard let feed else { return false }
        return feed.isVideoFeed || feed.isPodcast
    }
    private var opensInExternalApp: Bool {
        guard let feed else { return false }
        if feed.isRedditFeed { return RedditHelper.isAppInstalled }
        if feed.isInstagramFeed { return InstagramHelper.isAppInstalled }
        return false
    }

    @ViewBuilder
    private var feedAvatarView: some View {
        if let icon = icon {
            IconImage(icon, size: 20, cornerRadius: 4,
                      circle: isCircleIcon, skipInset: skipIconInset)
        } else if let acronymIcon {
            IconImage(acronymIcon, size: 20, cornerRadius: 4,
                      circle: isCircleIcon, skipInset: true)
        } else if let feedName {
            InitialsAvatarView(feedName, size: 20,
                               circle: isCircleIcon, cornerRadius: 4)
        } else if isCircleIcon {
            Circle()
                .fill(.secondary.opacity(0.2))
                .frame(width: 20, height: 20)
        } else {
            RoundedRectangle(cornerRadius: 4)
                .fill(.secondary.opacity(0.2))
                .frame(width: 20, height: 20)
        }
    }

    @ViewBuilder
    private var feedHeaderRow: some View {
        HStack(spacing: 6) {
            if let feed, let navigateToFeed {
                Button { navigateToFeed(feed) } label: {
                    HStack(spacing: 6) {
                        feedAvatarView
                        if let feedName {
                            Text(feedName)
                                .font(.footnote)
                                .fontWeight(.semibold)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                        }
                    }
                }
                .buttonStyle(.plain)
            } else {
                feedAvatarView
                if let feedName {
                    Text(feedName)
                        .font(.footnote)
                        .fontWeight(.semibold)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
            }

            if let date = article.publishedDate {
                Text("·")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                RelativeTimeText(date: date)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 4)

            if !feedManager.isRead(article) {
                UnreadDotView(isRead: false)
            }

            CompactFeedArticleRowOverflowMenu(article: article)
        }
    }

    @ViewBuilder
    private var thumbnail: some View {
        let width = thumbnailWidth
        let height = thumbnailHeight
        if let imageURL = article.imageURL, let url = URL(string: imageURL) {
            CachedAsyncImage(url: url, maxPixelSize: max(width, height) * 3, alignment: .center, placeholder: {
                Color.secondary.opacity(0.1)
                    .frame(width: width, height: height)
            })
            .frame(width: width, height: height)
            .blur(radius: article.hasSpoiler ? 12 : 0)
            .clipShape(.rect(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(.primary.opacity(0.2), lineWidth: 0.5)
            }
            .overlay {
                if showsPlayBadge || article.hasXVideoThumbnail {
                    Image(systemName: "play.fill")
                        .font(.caption)
                        .foregroundStyle(.white)
                        .padding(8)
                        .background(.black.opacity(0.45), in: .circle)
                }
            }
        }
    }

    var body: some View {
        let isRead = feedManager.isRead(article)
        let shouldDim = dimsReadItems && isRead
        VStack(alignment: .leading, spacing: 8) {
            feedHeaderRow

            HStack(alignment: .top, spacing: 10) {
                if thumbnailPlacement == .leading {
                    thumbnail
                }

                VStack(alignment: .leading, spacing: 6) {
                    let rowTitle = (article.filmMetadata?.filmTitle ?? article.displayTitle)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if InlineImageMarkup.containsInlineImages(rowTitle) {
                        InlineImageText(
                            text: rowTitle,
                            lineHeight: UIFont.preferredFont(forTextStyle: .subheadline).lineHeight,
                            isMarkdownStripped: true
                        )
                        .font(.subheadline)
                        .foregroundStyle(shouldDim ? .secondary : .primary)
                        .lineLimit(styleOptions.resolvedTitleLines(for: .feedCompact))
                        .truncationMode(.tail)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        Text(rowTitle)
                            .font(.subheadline)
                            .foregroundStyle(shouldDim ? .secondary : .primary)
                            .lineLimit(styleOptions.resolvedTitleLines(for: .feedCompact))
                            .truncationMode(.tail)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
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
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(summaryLineLimit)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if article.hasEngagementStats {
                        ArticleEngagementRow(score: article.score, commentCount: article.commentCount)
                    }

                    if showsActionBar {
                        Spacer(minLength: 0)

                        CompactFeedArticleRowActions(
                            article: article,
                            opensInExternalApp: opensInExternalApp
                        )
                    }
                }
                .frame(maxHeight: .infinity)

                if thumbnailPlacement == .trailing {
                    thumbnail
                }
            }
        }
        .task {
            if let feed {
                if let contentAuthor {
                    icon = await Iconography.shared.icon(for: contentAuthor)
                }
                if icon == nil {
                    icon = await Iconography.shared.icon(for: feed)
                }
            } else if article.isExternalBookmark {
                icon = await BookmarkSite.icon(for: article)
            }
        }
    }
}
