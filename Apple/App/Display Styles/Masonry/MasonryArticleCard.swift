import SwiftUI
import Hanami

struct MasonryArticleCard: View {

    @Environment(FeedManager.self) var feedManager
    let article: Article
    @State private var icon: UIImage?

    // Read straight from the feed so the card is complete on its first layout.
    private var feed: Feed? { feedManager.feed(forArticle: article) }
    private var acronymIcon: UIImage? { feed.flatMap { AcronymIconCache.shared.icon(for: $0) } }
    private var skipIconInset: Bool {
        guard let feed else { return false }
        return feed.isVideoFeed || feed.isXFeed || feed.isInstagramFeed
    }
    private var feedName: String? {
        if let feed { return feed.title }
        return article.isExternalBookmark ? BookmarkSite.name(of: article) : nil
    }
    private var isVideoFeed: Bool { skipIconInset }
    private var isCircleIcon: Bool { feed?.isCircleIcon ?? false }
    @State private var imageAspectRatio: CGFloat?
    @AppStorage(DisplayStyleOptions.storageKey(for: .masonry)) private var styleOptions = DisplayStyleOptions()

    private static let naturalMinAspectRatio: CGFloat = 0.55
    private static let naturalMaxAspectRatio: CGFloat = 1.6
    private static let uniformMinAspectRatio: CGFloat = 0.8
    private static let uniformMaxAspectRatio: CGFloat = 1.25
    private static let fallbackAspectRatio: CGFloat = 1.0

    private var showsFeedIcon: Bool { styleOptions.showFeedIcon ?? true }
    private var showsDate: Bool { styleOptions.showDate ?? false }
    private var overlaysText: Bool { styleOptions.overlayText ?? false }

    init(article: Article) {
        self.article = article
        if let imageURL = article.imageURL,
           let ratio = ImageAspectRatioCache.shared.aspectRatio(for: imageURL) {
            _imageAspectRatio = State(initialValue: ratio)
        }
    }

    private var effectiveAspectRatio: CGFloat {
        let ratio = imageAspectRatio ?? Self.fallbackAspectRatio
        let minRatio = styleOptions.resolvedMasonryImageShape == .uniform
            ? Self.uniformMinAspectRatio
            : Self.naturalMinAspectRatio
        let maxRatio = styleOptions.resolvedMasonryImageShape == .uniform
            ? Self.uniformMaxAspectRatio
            : Self.naturalMaxAspectRatio
        return min(max(ratio, minRatio), maxRatio)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottomLeading) {
                if let imageURL = article.imageURL, let url = URL(string: imageURL) {
                    Color.clear
                        .aspectRatio(effectiveAspectRatio, contentMode: .fit)
                        .overlay {
                            CachedAsyncImage(
                                url: url,
                                maxPixelSize: 800,
                                onImageLoaded: { image in
                                    guard image.size.height > 0 else { return }
                                    let ratio = image.size.width / image.size.height
                                    if imageAspectRatio != ratio {
                                        imageAspectRatio = ratio
                                    }
                                },
                                placeholder: {
                                    Rectangle()
                                        .fill(.secondary.opacity(0.15))
                                }
                            )
                        }
                        .blur(radius: article.hasSpoiler ? 16 : 0)
                        .clipped()
                        .clipShape(.rect(cornerRadius: 12))
                        .overlay {
                            RoundedRectangle(cornerRadius: 12)
                                .strokeBorder(.primary.opacity(0.2), lineWidth: 0.5)
                        }
                } else {
                    masonryFallbackBackground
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
                            .fontWeight(feedManager.isRead(article) ? .regular : .semibold)
                            .lineLimit(styleOptions.resolvedTitleLines(for: .masonry))
                            .multilineTextAlignment(.leading)
                            .foregroundStyle(.white.opacity(feedManager.isRead(article) ? 0.7 : 1.0))
                        if showsDate, let date = article.publishedDate {
                            RelativeTimeText(date: date)
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.8))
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
                        .fontWeight(feedManager.isRead(article) ? .regular : .semibold)
                        .lineLimit(styleOptions.resolvedTitleLines(for: .masonry))
                        .multilineTextAlignment(.leading)
                        .foregroundStyle(feedManager.isRead(article) ? .secondary : .primary)

                    Spacer(minLength: 0)
                }

                if showsDate, let date = article.publishedDate {
                    RelativeTimeText(date: date)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .contentShape(.rect)
        .task {
            if let feed {
                icon = await Iconography.shared.icon(for: feed)
            } else if article.isExternalBookmark {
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

    private var masonryFallbackBackground: some View {
        FeedIconPlaceholder(
            icon: icon,
            acronymIcon: acronymIcon,
            feedName: feedName,
            isCircleIcon: isCircleIcon,
            iconSize: 40,
            cornerRadius: 12,
            fallback: .symbol("doc.text")
        )
        .aspectRatio(16 / 9, contentMode: .fit)
    }
}
