import SwiftUI
import Hanami

struct MagazineArticleCard: View {

    @Environment(FeedManager.self) var feedManager
    let article: Article
    @State private var icon: UIImage?
    @State private var feedName: String?
    @State private var acronymIcon: UIImage?
    @State private var skipIconInset = false
    @State private var isVideoFeed = false
    @State private var isCircleIcon = false
    @State private var shouldCenterImage = false
    @AppStorage(DisplayStyleOptions.storageKey(for: .magazine)) private var styleOptions = DisplayStyleOptions()

    private var showsFeedIcon: Bool { styleOptions.showFeedIcon ?? true }
    private var showsFeedName: Bool { styleOptions.showFeedName ?? false }
    private var showsDate: Bool { styleOptions.showDate ?? true }
    private var overlaysText: Bool { styleOptions.overlayText ?? false }
    private var summaryLineLimit: Int { styleOptions.resolvedSummaryLineSelection(default: 0) }
    private var usesPortraitPoster: Bool {
        article.usesPortraitPosterLayout
            || feedManager.feed(forArticle: article)?.isLetterboxdFeed == true
            || ImageAspectRatioCache.shared.isPortrait(urlString: article.imageURL)
            || ImageAspectRatioCache.shared.isConsistentlyPortrait(feedID: article.feedID)
    }

    private var imageRatio: CGFloat {
        if usesPortraitPoster { return 2.0 / 3.0 }
        return CGFloat(styleOptions.resolvedImageAspectRatio(default: .standard).widthToHeightRatio ?? (4.0 / 3.0))
    }

    var body: some View {
        let isRead = feedManager.isRead(article)
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottomLeading) {
                if let imageURL = article.imageURL, let url = URL(string: imageURL) {
                    Color.clear
                        .aspectRatio(imageRatio, contentMode: .fit)
                        .overlay {
                            CachedAsyncImage(url: url, maxPixelSize: 800,
                                             alignment: shouldCenterImage ? .center : .top) {
                                Rectangle()
                                    .fill(.secondary.opacity(0.15))
                            }
                        }
                        .blur(radius: article.hasSpoiler ? 16 : 0)
                        .clipped()
                        .clipShape(.rect(cornerRadius: 12))
                        .overlay {
                            RoundedRectangle(cornerRadius: 12)
                                .strokeBorder(.primary.opacity(0.2), lineWidth: 0.5)
                        }
                } else {
                    magazineFallbackBackground
                }

                if overlaysText {
                    LinearGradient(
                        colors: [.black.opacity(0.75), .black.opacity(0.2), .clear],
                        startPoint: .bottom,
                        endPoint: .top
                    )
                    .clipShape(.rect(cornerRadius: 12))

                    VStack(alignment: .leading, spacing: 4) {
                        if showsFeedIcon {
                            feedIconOverlay
                        }
                        Text(article.displayTitle)
                            .font(.subheadline)
                            .fontWeight(isRead ? .regular : .semibold)
                            .lineLimit(styleOptions.resolvedTitleLines(for: .magazine) ?? 2)
                            .multilineTextAlignment(.leading)
                            .foregroundStyle(.white.opacity(isRead ? 0.7 : 1.0))
                        if article.hasEngagementStats {
                    ArticleEngagementRow(
                        score: article.score,
                        commentCount: article.commentCount,
                        font: .caption2
                    )
                }

                if showsFeedName || showsDate {
                            metadataOverlayRow
                        }
                    }
                    .padding(10)
                } else if showsFeedIcon {
                    feedIconOverlay
                        .padding(6)
                }
            }
            // Shape shadow behind the image: shadowing the whole card forces
            // an offscreen pass per card and casts under the title text too.
            .background {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(.systemBackground))
                    .shadow(color: .black.opacity(0.05), radius: 2, y: 1)
            }

            if !overlaysText {
                HStack(spacing: 4) {
                    Text(article.displayTitle)
                        .font(.subheadline)
                        .fontWeight(isRead ? .regular : .semibold)
                        .lineLimit(styleOptions.resolvedTitleLines(for: .magazine) ?? 2)
                        .multilineTextAlignment(.leading)
                        .foregroundStyle(isRead ? .secondary : .primary)

                    Spacer(minLength: 0)
                }

                if summaryLineLimit > 0, article.hasMeaningfulSummary, let summary = article.summary {
                    SummaryText(summary: summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(summaryLineLimit)
                }

                if article.hasEngagementStats {
                    ArticleEngagementRow(
                        score: article.score,
                        commentCount: article.commentCount,
                        font: .caption2
                    )
                }

                if showsFeedName || showsDate {
                    HStack(spacing: 4) {
                        if showsFeedName, let feedName {
                            Text(feedName)
                                .lineLimit(1)
                        }
                        if showsFeedName && showsDate && feedName != nil && article.publishedDate != nil {
                            Text("·")
                        }
                        if showsDate, let date = article.publishedDate {
                            RelativeTimeText(date: date)
                        }
                    }
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                }
            }

            Spacer(minLength: 0)
        }
        .contentShape(.rect)
        .task {
            if let feed = feedManager.feed(forArticle: article) {
                feedName = feed.title
                acronymIcon = AcronymIconCache.shared.icon(for: feed)
                isVideoFeed = feed.isVideoFeed || feed.isXFeed || feed.isInstagramFeed
                isCircleIcon = feed.isCircleIcon
                skipIconInset = feed.isVideoFeed || feed.isXFeed || feed.isInstagramFeed
                shouldCenterImage = CenteredImageDomains.shouldCenterImage(feedDomain: feed.domain)
                icon = await Iconography.shared.icon(for: feed)
            } else if article.isExternalBookmark {
                feedName = BookmarkSite.name(of: article)
                icon = await BookmarkSite.icon(for: article)
            }
        }
    }

    @ViewBuilder
    private var feedIconOverlay: some View {
        if let icon {
            IconImage(icon, size: 20, cornerRadius: 4,
                      circle: isVideoFeed, skipInset: skipIconInset)
        } else if let acronymIcon {
            IconImage(acronymIcon, size: 20, cornerRadius: 4,
                      circle: isVideoFeed, skipInset: true)
        } else if let feedName {
            InitialsAvatarView(feedName, size: 20, circle: isVideoFeed, cornerRadius: 4)
        }
    }

    private var metadataOverlayRow: some View {
        HStack(spacing: 4) {
            if showsFeedName, let feedName {
                Text(feedName)
                    .lineLimit(1)
            }
            if showsFeedName && showsDate && feedName != nil && article.publishedDate != nil {
                Text("·")
            }
            if showsDate, let date = article.publishedDate {
                RelativeTimeText(date: date)
            }
        }
        .font(.caption2)
        .foregroundStyle(.white.opacity(0.8))
    }

    private var magazineFallbackBackground: some View {
        FeedIconPlaceholder(
            icon: icon,
            acronymIcon: acronymIcon,
            feedName: feedName,
            isCircleIcon: isCircleIcon,
            iconSize: 40,
            cornerRadius: 12,
            fallback: .symbol("doc.text")
        )
        .aspectRatio(imageRatio, contentMode: .fit)
    }
}
