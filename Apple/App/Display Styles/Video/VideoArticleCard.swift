import SwiftUI
import Hanami

struct VideoArticleCard: View {

    @Environment(FeedManager.self) var feedManager
    @Environment(\.navigateToFeed) var navigateToFeed
    let article: Article
    @State private var icon: UIImage?
    @State private var feedName: String?
    @State private var acronymIcon: UIImage?
    @State private var feed: Feed?
    @AppStorage(DisplayStyleOptions.storageKey(for: .video)) private var styleOptions = DisplayStyleOptions()

    private var showsAvatar: Bool { styleOptions.showFeedIcon ?? true }
    private var showsDurationBadge: Bool { styleOptions.showDurationBadge ?? true }
    private var titleLineLimit: Int { styleOptions.resolvedTitleLines(for: .video) ?? 2 }

    private var formattedDuration: String? {
        guard showsDurationBadge, let duration = article.duration, duration > 0 else { return nil }
        let hours = duration / 3600
        let minutes = (duration % 3600) / 60
        let seconds = duration % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }

    @ViewBuilder
    private var feedAvatarView: some View {
        if let icon = icon {
            IconImage(icon, size: 36, circle: true, skipInset: true)
        } else if let acronymIcon {
            IconImage(acronymIcon, size: 36, circle: true, skipInset: true)
        } else if let feedName {
            InitialsAvatarView(feedName, size: 36, circle: true)
        } else {
            Circle()
                .fill(.secondary.opacity(0.2))
                .frame(width: 36, height: 36)
        }
    }

    var body: some View {
        Group {
            if styleOptions.resolvedVideoLayout == .compact {
                compactLayout
            } else {
                standardLayout
            }
        }
        .task {
            if let loadedFeed = feedManager.feed(forArticle: article) {
                feed = loadedFeed
                feedName = loadedFeed.title
                acronymIcon = AcronymIconCache.shared.icon(for: loadedFeed)
                icon = await Iconography.shared.icon(for: loadedFeed)
            } else if article.isExternalBookmark {
                feedName = BookmarkSite.name(of: article)
                icon = await BookmarkSite.icon(for: article)
            }
        }
    }

    private var standardLayout: some View {
        let isInset = styleOptions.resolvedVideoLayout == .inset
        return VStack(alignment: .leading, spacing: 12) {
            thumbnailView
                .clipShape(.rect(cornerRadius: isInset ? 12 : 0))
                .padding(.horizontal, isInset ? 16 : 0)

            HStack(alignment: .top, spacing: 12) {
                if showsAvatar {
                    if let feed, let navigateToFeed {
                        Button { navigateToFeed(feed) } label: { feedAvatarView }
                            .buttonStyle(.plain)
                    } else {
                        feedAvatarView
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(article.displayTitle)
                        .font(.body)
                        .fontWeight(.semibold)
                        .foregroundStyle(feedManager.isRead(article) ? .secondary : .primary)
                        .lineLimit(titleLineLimit)
                        .multilineTextAlignment(.leading)

                    metadataRow
                }

                Spacer(minLength: 0)

                overflowMenu
            }
            .padding(.horizontal, 16)
        }
    }

    private var compactLayout: some View {
        HStack(alignment: .top, spacing: 12) {
            thumbnailView
                .frame(width: 150)
                .clipShape(.rect(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 4) {
                Text(article.displayTitle)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(feedManager.isRead(article) ? .secondary : .primary)
                    .lineLimit(titleLineLimit)
                    .multilineTextAlignment(.leading)

                metadataRow
            }

            Spacer(minLength: 0)

            overflowMenu
        }
        .padding(.horizontal, 16)
    }

    private var thumbnailView: some View {
        Group {
            if let imageURL = article.imageURL, let url = URL(string: imageURL) {
                Color.clear
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay {
                        CachedAsyncImage(url: url, maxPixelSize: 1200) {
                            Rectangle()
                                .fill(.secondary.opacity(0.15))
                        }
                    }
                    .clipped()
            } else {
                Rectangle()
                    .fill(.secondary.opacity(0.15))
                    .aspectRatio(16 / 9, contentMode: .fit)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if let formattedDuration {
                Text(formattedDuration)
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.black.opacity(0.75), in: .rect(cornerRadius: 4))
                    .padding(6)
            }
        }
    }

    private var metadataRow: some View {
        HStack(spacing: 4) {
            if let feed, let feedName, let navigateToFeed {
                Button { navigateToFeed(feed) } label: {
                    Text(feedName)
                }
                .buttonStyle(.plain)
            } else if let feedName {
                Text(feedName)
            }
            if let date = article.publishedDate {
                Text("·")
                RelativeTimeText(date: date)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    private var overflowMenu: some View {
        Menu {
            Button {
                feedManager.toggleRead(article)
            } label: {
                Label(
                    feedManager.isRead(article)
                        ? String(localized: "Article.MarkUnplayed", table: "Articles")
                        : String(localized: "Article.MarkPlayed", table: "Articles"),
                    systemImage: feedManager.isRead(article) ? "arrow.uturn.backward" : "checkmark"
                )
            }
            Divider()
            Button {
                feedManager.toggleBookmark(article)
            } label: {
                Label(
                    feedManager.isBookmarked(article)
                        ? String(localized: "Article.RemoveBookmark", table: "Articles")
                        : String(localized: "Article.Bookmark", table: "Articles"),
                    systemImage: feedManager.isBookmarked(article) ? "bookmark.fill" : "bookmark"
                )
            }
            ArticleGoToFeedMenuButton(article: article)
            Button {
                UIPasteboard.general.string = article.url
            } label: {
                Label(
                    String(localized: "Article.CopyLink", table: "Articles"),
                    systemImage: "link"
                )
            }
            if let shareURL = URL(string: article.url) {
                ShareLink(item: shareURL) {
                    Label(
                        String(localized: "Article.Share", table: "Articles"),
                        systemImage: "square.and.arrow.up"
                    )
                }
            }
            BookmarkMenuItems(article: article)
        } label: {
            Image(systemName: "ellipsis")
                .frame(width: 28, height: 28)
                .contentShape(.rect)
        }
    }
}
