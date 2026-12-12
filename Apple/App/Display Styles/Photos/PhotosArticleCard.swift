import SwiftUI
import Hanami

struct PhotosArticleCard: View {

    @Environment(FeedManager.self) var feedManager
    let article: Article
    @State private var icon: UIImage?
    @State private var photoImage: UIImage?
    @State private var imageAspectRatio: CGFloat?
    @State private var isCaptionExpanded = false
    @AppStorage(DisplayStyleOptions.storageKey(for: .photos)) private var styleOptions = DisplayStyleOptions()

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

    private static let imageMaxPixelSize: CGFloat = 1600

    init(article: Article) {
        self.article = article
        let aspectSourceURL = article.carouselImageURLs.count > 1
            ? article.carouselImageURLs.first
            : article.imageURL
        if let aspectSourceURL,
           let ratio = ImageAspectRatioCache.shared.aspectRatio(for: aspectSourceURL) {
            _imageAspectRatio = State(initialValue: ratio)
        }
        guard article.carouselImageURLs.count <= 1,
              let imageURL = article.imageURL,
              let url = URL(string: imageURL) else { return }
        let cacheKey = CachedAsyncImage<EmptyView>.cacheKey(url, Self.imageMaxPixelSize)
        if let cachedImage = ImageMemoryCache.shared.image(forKey: cacheKey),
           Self.isDisplayableSize(cachedImage) {
            _photoImage = State(initialValue: cachedImage)
        }
    }

    private static func isDisplayableSize(_ image: UIImage) -> Bool {
        let pixelWidth = image.size.width * image.scale
        let pixelHeight = image.size.height * image.scale
        return pixelWidth > 100 || pixelHeight > 100
    }

    private var captionText: String? {
        let isPhotoFeed = feed?.isInstagramFeed == true || feed?.isPhotoViewDomain == true
        let title = article.displayTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let summary = article.summary?.trimmingCharacters(in: .whitespacesAndNewlines)
        switch styleOptions.resolvedPhotosCaptionSource {
        case .summaryOrTitle:
            return isPhotoFeed ? (summary?.isEmpty == false ? summary : title) : title
        case .title:
            return title.isEmpty ? nil : title
        case .summary:
            return summary?.isEmpty == false ? summary : nil
        case .both:
            if let summary, !summary.isEmpty, summary != title {
                return "\(title)\n\(summary)"
            }
            return title.isEmpty ? nil : title
        }
    }

    private var captionLineLimit: Int? {
        if isCaptionExpanded { return nil }
        if let explicitLines = styleOptions.summaryLines {
            return explicitLines < 0 ? nil : explicitLines
        }
        let isPhotoFeed = feed?.isInstagramFeed == true || feed?.isPhotoViewDomain == true
        return isPhotoFeed ? nil : 3
    }

    var body: some View {
        let usesCardLayout = styleOptions.useCardLayout ?? false
        VStack(alignment: .leading, spacing: 0) {
            PhotosArticleCardHeader(
                article: article,
                feed: feed,
                feedName: feedName,
                icon: icon,
                acronymIcon: acronymIcon,
                skipIconInset: skipIconInset,
                showUnreadDot: styleOptions.showUnreadDot ?? true
            )

            PhotosArticleCardMedia(
                article: article,
                maxPixelSize: Self.imageMaxPixelSize,
                photoImage: $photoImage,
                imageAspectRatio: $imageAspectRatio,
                aspectCap: styleOptions.resolvedImageAspectRatio(default: .portrait),
                onDoubleTap: {
                    Haptics.impact(.light)
                    feedManager.toggleBookmark(article)
                }
            )

            if captionLineLimit != 0, let captionText, !captionText.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ArticleLink(article: article, label: {
                        Text(captionText)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                            .lineLimit(captionLineLimit)
                            .multilineTextAlignment(.leading)
                    })
                    .buttonStyle(.plain)

                    if let limit = captionLineLimit, captionText.count > limit * 42 {
                        Button {
                            withAnimation(.smooth.speed(2.0)) {
                                isCaptionExpanded = true
                            }
                        } label: {
                            Text(String(localized: "StyleOption.More", table: "Articles"))
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
            }

            if (styleOptions.showDate ?? true), let date = article.publishedDate {
                RelativeTimeText(date: date)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
            }

            if styleOptions.showActionBar ?? true {
                PhotosArticleCardActions(article: article, photoImage: photoImage)
            }

            if !usesCardLayout {
                Divider()
                    .padding(.top, 4)
            }
        }
        .background(usesCardLayout ? Color(.secondarySystemGroupedBackground) : Color.clear)
        .clipShape(.rect(cornerRadius: usesCardLayout ? 16 : 0))
        .padding(.horizontal, usesCardLayout ? 12 : 0)
        .padding(.vertical, usesCardLayout ? 8 : 0)
        .task {
            if let feed {
                icon = await Iconography.shared.icon(for: feed)
            } else if article.isExternalBookmark {
                icon = await BookmarkSite.icon(for: article)
            }
        }
        .onAppear {
            guard photoImage == nil, feedManager.carouselImageURLs(for: article).count <= 1,
                  let imageURL = article.imageURL else { return }
            photoImage = CachedAsyncImage<EmptyView>.cachedImage(
                for: URL(string: imageURL), maxPixelSize: Self.imageMaxPixelSize
            )
        }
        .onDisappear {
            photoImage = nil
        }
        .task(id: article.imageURL) {
            guard feedManager.carouselImageURLs(for: article).count <= 1,
                  let imageURL = article.imageURL,
                  let url = URL(string: imageURL) else { return }
            let loaded = await CachedAsyncImage<EmptyView>.loadImage(
                from: url, maxPixelSize: Self.imageMaxPixelSize
            )
            guard !Task.isCancelled, let loaded, loaded.size.height > 0 else { return }
            guard Self.isDisplayableSize(loaded) else {
                imageAspectRatio = nil
                return
            }
            let aspect = loaded.size.width / loaded.size.height
            if imageAspectRatio != aspect {
                imageAspectRatio = aspect
            }
            if photoImage !== loaded {
                photoImage = loaded
            }
        }
    }
}
