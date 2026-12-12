import SwiftUI
import Hanami

struct FeedArticleRow: View {

    @Environment(FeedManager.self) var feedManager
    @Environment(\.openURL) var openURL
    @Environment(\.navigateToFeed) var navigateToFeed
    let article: Article
    let imageLayout: FeedImageLayout
    @State private var icon: UIImage?
    @AppStorage(DisplayStyleOptions.storageKey(for: .feed)) private var styleOptions = DisplayStyleOptions()
    @State private var imageAspectRatio: CGFloat?
    @State private var loadedImage: UIImage?
    @State private var isImageUndisplayable = false
    @State private var contentColumnWidth: CGFloat = 0

    private static let imageMaxPixelSize: CGFloat = 1200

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
    private var allowsUnlimitedTitleLines: Bool {
        guard let feed else { return false }
        return feed.isXFeed || feed.isInstagramFeed
    }
    private var titleLineLimit: Int? {
        if allowsUnlimitedTitleLines && styleOptions.titleLines == nil { return nil }
        return styleOptions.resolvedTitleLines(for: .feed)
    }
    private var isLinkFeed: Bool {
        guard let feed else { return article.isExternalBookmark }
        return !feed.isSocialFeed && !feed.isFediverseFeed && !feed.isBlueskyFeed
    }
    private var shouldCenterImage: Bool {
        guard let feed else { return false }
        return CenteredImageDomains.shouldCenterImage(feedDomain: feed.domain)
    }

    init(article: Article, imageLayout: FeedImageLayout = .carousel) {
        self.article = article
        self.imageLayout = imageLayout
        guard let imageURL = article.imageURL, let url = URL(string: imageURL) else { return }
        if let widthOverHeight = ImageAspectRatioCache.shared.aspectRatio(for: imageURL),
           widthOverHeight > 0 {
            _imageAspectRatio = State(initialValue: 1 / widthOverHeight)
        }
        let cacheKey = CachedAsyncImage<EmptyView>.cacheKey(url, Self.imageMaxPixelSize)
        if let cachedImage = ImageMemoryCache.shared.image(forKey: cacheKey),
           Self.isDisplayableSize(cachedImage) {
            _loadedImage = State(initialValue: cachedImage)
        }
    }

    #if !os(visionOS)
    // The scene walk is too costly per row per render; the screen reference is
    // stable while its live bounds stay orientation-correct.
    private static let mainScreen: UIScreen? = UIApplication.shared.connectedScenes
        .compactMap { $0 as? UIWindowScene }
        .first?.screen
    #endif

    var body: some View {
        let isRead = feedManager.isRead(article)
        let shouldDim = (styleOptions.dimReadItems ?? false) && isRead
        HStack(alignment: .top, spacing: 10) {
            if styleOptions.showFeedIcon ?? true {
                if let feed, let navigateToFeed {
                    Button { navigateToFeed(feed) } label: { feedAvatarView }
                        .buttonStyle(.plain)
                } else {
                    feedAvatarView
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    if let feed, let feedName, let navigateToFeed {
                        Button { navigateToFeed(feed) } label: {
                            Text(feedName)
                                .font(.subheadline)
                                .fontWeight(.bold)
                                .foregroundStyle(shouldDim ? .secondary : .primary)
                                .lineLimit(1)
                        }
                        .buttonStyle(.plain)
                    } else if let feedName {
                        Text(feedName)
                            .font(.subheadline)
                            .fontWeight(.bold)
                            .foregroundStyle(shouldDim ? .secondary : .primary)
                            .lineLimit(1)
                    }

                    if let date = article.publishedDate {
                        Text("·")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        RelativeTimeText(date: date)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    if !isRead {
                        UnreadDotView(isRead: false)
                    }
                }

                bodyTextView(shouldDim: shouldDim)

                let carouselURLs = imageLayout == .single ? [] : multipleImageURLs
                if carouselURLs.count > 1 {
                    Group {
                        if imageLayout == .grid {
                            FeedImageGridView(
                                urls: carouselURLs,
                                height: CGFloat(styleOptions.resolvedMediaSize.gridHeight)
                            )
                        } else {
                            FeedImageCarouselView(
                                urls: carouselURLs,
                                height: CGFloat(styleOptions.resolvedMediaSize.carouselHeight)
                            )
                        }
                    }
                    .blur(radius: article.hasSpoiler ? 20 : 0)
                    .padding(.top, 4)
                } else if loadedImage != nil || reservesImageSpace {
                    Color.clear
                        .frame(maxWidth: imageAspectRatio ?? 0 > 1 ? nil : .infinity)
                        .frame(height: imageHeight)
                        .overlay(alignment: imageOverlayAlignment) {
                            if let loadedImage {
                                Group {
                                    if styleOptions.resolvedFeedImageScale == .fit {
                                        Image(uiImage: loadedImage)
                                            .resizable()
                                            .scaledToFit()
                                    } else {
                                        Image(uiImage: loadedImage)
                                            .resizable()
                                            .scaledToFill()
                                    }
                                }
                                .debugLayout()
                            } else {
                                Rectangle()
                                    .fill(.secondary.opacity(0.1))
                            }
                        }
                        .blur(radius: article.hasSpoiler ? 20 : 0)
                        .clipped()
                        .clipShape(.rect(cornerRadius: 12))
                        .overlay {
                            RoundedRectangle(cornerRadius: 12)
                                .strokeBorder(.primary.opacity(0.2), lineWidth: 0.5)
                        }
                        .overlay(alignment: .bottomLeading) {
                            if let imageOverlayTitle {
                                FeedImageTitleOverlay(title: imageOverlayTitle)
                            }
                        }
                        .overlay {
                            if showsPlayBadge || article.hasXVideoThumbnail {
                                Image(systemName: "play.fill")
                                    .font(.title)
                                    .foregroundStyle(.white)
                                    .padding(16)
                                    .background(.black.opacity(0.45), in: .circle)
                            }
                        }
                        .padding(.top, 4)
                        .transition(.opacity)
                }

                if styleOptions.showActionBar ?? true {
                    HStack {
                        Button {
                            if article.isYouTubeURL && ContentOpenMode.opensInReader(article.url) {
                                feedManager.markRead(article)
                                MediaPresenter.shared.presentYouTube(article)
                            } else if article.isYouTubeURL {
                                YouTubeHelper.openInApp(url: article.url)
                            } else if let url = URL(string: article.url) {
                                openURL(url)
                            }
                        } label: {
                            Image(systemName: article.isYouTubeURL && YouTubeHelper.isAppInstalled ? "play.rectangle" : "arrow.up.forward.square")
                        }
                        .buttonStyle(.plain)

                        Spacer()

                        Button {
                            Haptics.impact(.light)
                            UIPasteboard.general.string = article.url
                        } label: {
                            Image(systemName: "square.on.square")
                        }
                        .buttonStyle(.plain)

                        Spacer()

                        Button {
                            Haptics.impact(.light)
                            feedManager.toggleRead(article)
                        } label: {
                            Image(
                                systemName: isRead
                                    ? "envelope" : "envelope.open"
                            )
                        }
                        .buttonStyle(.plain)

                        Spacer()

                        Button {
                            Haptics.impact(.light)
                            feedManager.toggleBookmark(article)
                        } label: {
                            Image(systemName: feedManager.isBookmarked(article) ? "bookmark.fill" : "bookmark")
                        }
                        .buttonStyle(.plain)

                        Spacer()

                        if let shareURL = URL(string: article.url) {
                            ShareLink(item: shareURL) {
                                Image(systemName: "square.and.arrow.up")
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(.secondary)
                }
            }
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { newWidth in
                if abs(contentColumnWidth - newWidth) > 1 {
                    contentColumnWidth = newWidth
                }
            }
        }
        .onAppear {
            guard loadedImage == nil, let imageURL = article.imageURL else { return }
            loadedImage = CachedAsyncImage<EmptyView>.cachedImage(
                for: URL(string: imageURL), maxPixelSize: Self.imageMaxPixelSize
            )
        }
        .onDisappear {
            loadedImage = nil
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
        .task(id: article.imageURL) {
            guard let imageURL = article.imageURL, let url = URL(string: imageURL) else {
                loadedImage = nil
                imageAspectRatio = nil
                return
            }
            let image = await CachedAsyncImage<EmptyView>.loadImage(
                from: url, maxPixelSize: Self.imageMaxPixelSize
            )
            guard !Task.isCancelled, let image else { return }
            guard Self.isDisplayableSize(image) else {
                isImageUndisplayable = true
                return
            }
            let aspect = image.size.height / image.size.width
            if imageAspectRatio != aspect {
                imageAspectRatio = aspect
            }
            if loadedImage !== image {
                loadedImage = image
            }
        }
    }
}

private extension FeedArticleRow {

    var reservesImageSpace: Bool {
        article.imageURL != nil && imageAspectRatio != nil && !isImageUndisplayable
    }

    static func isDisplayableSize(_ image: UIImage) -> Bool {
        let pixelWidth = image.size.width * image.scale
        let pixelHeight = image.size.height * image.scale
        return pixelWidth > 100 || pixelHeight > 100
    }

    @ViewBuilder
    func bodyTextView(shouldDim: Bool) -> some View {
        let trimmedTitle = article.displayTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let primaryColor: Color = shouldDim ? .secondary : .primary
        switch styleOptions.resolvedFeedBodyMode {
        case .summaryOrTitle:
            Group {
                if article.hasMeaningfulSummary, let summary = article.summary {
                    SummaryText(summary: summary)
                } else {
                    Text(trimmedTitle)
                }
            }
            .font(.subheadline)
            .foregroundStyle(primaryColor)
            .lineLimit(titleLineLimit)
            .truncationMode(.tail)
        case .titleAndSummary:
            Text(trimmedTitle)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(primaryColor)
                .lineLimit(titleLineLimit)
                .truncationMode(.tail)
            if article.hasMeaningfulSummary, let summary = article.summary, !Self.summary(summary, beginsWith: trimmedTitle) {
                SummaryText(summary: summary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(titleLineLimit)
                    .truncationMode(.tail)
            }
        case .titleOnly:
            Text(trimmedTitle)
                .font(.subheadline)
                .foregroundStyle(primaryColor)
                .lineLimit(titleLineLimit)
                .truncationMode(.tail)
        }
    }

    var multipleImageURLs: [URL] {
        article.carouselImageURLs.compactMap { URL(string: $0) }
    }

    var imageOverlayTitle: String? {
        guard isLinkFeed, article.hasMeaningfulSummary, let summary = article.summary else { return nil }
        let title = article.displayTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !Self.summary(summary, beginsWith: title) else { return nil }
        return title
    }

    // Untitled items take their title from the description with every tag and line
    // break stripped, while the summary keeps Markdown links, markers and line breaks.
    static func summary(_ summary: String, beginsWith title: String) -> Bool {
        let comparableSummary = SummaryText.stripped(summary).lazy.filter { !$0.isWhitespace }
        let comparableTitle = title.filter { !$0.isWhitespace }.prefix(40)
        return comparableSummary.starts(with: comparableTitle)
    }

    var imageHeight: CGFloat {
        guard let imageAspectRatio else { return 180 }
        let measuredWidth: CGFloat
        if contentColumnWidth > 0 {
            measuredWidth = contentColumnWidth
        } else {
            #if os(visionOS)
            measuredWidth = 375 - 86
            #else
            measuredWidth = (Self.mainScreen?.bounds.width ?? 375) - 86
            #endif
        }
        let naturalHeight = measuredWidth * imageAspectRatio
        let heightCap = styleOptions.resolvedFeedImageHeightCap
        if heightCap <= 0 {
            return max(naturalHeight, 180)
        }
        return min(max(naturalHeight, 180), CGFloat(heightCap))
    }

    var imageOverlayAlignment: Alignment {
        if shouldCenterImage { return .center }
        return imageAspectRatio ?? 0 > 1 ? .leading : .top
    }

    @ViewBuilder
    var feedAvatarView: some View {
        if let icon = icon {
            IconImage(icon, size: 40, cornerRadius: 8,
                      circle: isCircleIcon, skipInset: skipIconInset)
        } else if let acronymIcon {
            IconImage(acronymIcon, size: 40, cornerRadius: 8,
                      circle: isCircleIcon, skipInset: true)
        } else if let feedName {
            InitialsAvatarView(feedName, size: 40,
                               circle: isCircleIcon, cornerRadius: 8)
        } else if isCircleIcon {
            Circle()
                .fill(.secondary.opacity(0.2))
                .frame(width: 40, height: 40)
        } else {
            RoundedRectangle(cornerRadius: 8)
                .fill(.secondary.opacity(0.2))
                .frame(width: 40, height: 40)
        }
    }
}
