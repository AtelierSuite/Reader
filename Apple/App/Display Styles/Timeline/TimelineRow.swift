import Hanami
import SwiftUI

struct TimelineRow: View {

    @Environment(FeedManager.self) private var feedManager
    @Environment(\.colorScheme) private var colorScheme
    let article: Article
    let isFirst: Bool
    let isLast: Bool
    var isFeatured = false
    @State private var icon: UIImage?
    @AppStorage(DisplayStyleOptions.storageKey(for: .timeline)) private var styleOptions = DisplayStyleOptions()

    private var feed: Feed? { feedManager.feed(forArticle: article) }
    private var acronymIcon: UIImage? { feed.flatMap { AcronymIconCache.shared.icon(for: $0) } }
    private var showsFeedName: Bool { styleOptions.showFeedName ?? false }
    private var showsSummary: Bool { (styleOptions.summaryLines ?? 0) > 0 }
    private var showsThumbnail: Bool { styleOptions.showThumbnail ?? false }
    private var usesFeedIconColor: Bool { styleOptions.resolvedTimelineDotColor == .feedIcon }

    private var dotColor: Color {
        if usesFeedIconColor, let iconColor = icon?.cardBackgroundColor(isDarkMode: colorScheme == .dark) {
            return iconColor
        }
        return Color.platformAccent
    }

    var body: some View {
        let isRead = feedManager.isRead(article)
        HStack(alignment: .top, spacing: 0) {
            timeColumnView
                .frame(minWidth: 52, alignment: .trailing)
                .padding(.top, 12)

            TimelineConnector(isFirst: isFirst, isLast: isLast, isRead: isRead, dotColor: dotColor)
                .frame(width: 28)

            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(article.displayTitle)
                        .font(isFeatured ? .body : .subheadline)
                        .fontWeight(titleWeight(isRead: isRead))
                        .foregroundStyle(isRead ? .secondary : .primary)
                        .lineLimit(titleLineLimit)

                    if showsSummary, article.hasMeaningfulSummary, let summary = article.summary {
                        SummaryText(summary: summary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    if article.hasEngagementStats {
                        ArticleEngagementRow(
                            score: article.score,
                            commentCount: article.commentCount,
                            font: .caption2
                        )
                    }

                    if showsFeedName, let feedTitle = feed?.title {
                        HStack(spacing: 5) {
                            if let icon {
                                IconImage(icon, size: 14, cornerRadius: 3, circle: feed?.isCircleIcon ?? false)
                            } else if let acronymIcon {
                                IconImage(acronymIcon, size: 14, cornerRadius: 3, circle: feed?.isCircleIcon ?? false, skipInset: true)
                            }
                            Text(feedTitle)
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if showsThumbnail, let imageURL = article.imageURL, let url = URL(string: imageURL) {
                    let isPortrait = article.usesPortraitPosterLayout
                        || feed?.isLetterboxdFeed == true
                        || ImageAspectRatioCache.shared.isPortrait(urlString: imageURL)
                    let thumbWidth: CGFloat = isPortrait ? 32 : 40
                    let thumbHeight: CGFloat = isPortrait ? 48 : 40
                    CachedAsyncImage(url: url, maxPixelSize: 144) {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(.secondary.opacity(0.15))
                    }
                    .frame(width: thumbWidth, height: thumbHeight)
                    .clipShape(.rect(cornerRadius: 6))
                }
            }
            .padding(.vertical, 12)
        }
        .task(id: showsFeedName || usesFeedIconColor) {
            guard (showsFeedName || usesFeedIconColor), icon == nil, let feed else { return }
            icon = await Iconography.shared.icon(for: feed)
        }
    }

    @ViewBuilder
    private var timeColumnView: some View {
        if let date = article.publishedDate {
            Group {
                if styleOptions.resolvedTimelineTimeFormat == .clock {
                    Text(date.formatted(date: .omitted, time: .shortened))
                } else {
                    RelativeTimeText(date: date)
                }
            }
            .font(isFeatured ? .subheadline : .caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
        } else {
            Text("")
                .font(isFeatured ? .subheadline : .caption)
        }
    }

    private var titleLineLimit: Int {
        if isFeatured && styleOptions.titleLines == nil { return 3 }
        return styleOptions.resolvedTitleLines(for: .timeline) ?? 2
    }

    private func titleWeight(isRead: Bool) -> Font.Weight {
        if isFeatured { return .semibold }
        return isRead ? .regular : .medium
    }
}
