import SwiftUI
import Hanami

struct ScrollArticlePage: View {

    @Environment(FeedManager.self) var feedManager
    @Environment(\.openURL) private var openURL
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.navigateToFeed) private var navigateToFeed

    let article: Article
    let pageSize: CGSize
    let contextInsets: EdgeInsets
    let isExpanded: Bool
    let onTapContent: () -> Void
    let onAdvance: () -> Void

    @State private var feed: Feed?
    @State private var icon: UIImage?
    @State private var acronymIcon: UIImage?
    @State private var feedName: String?
    @State private var isVideoFeed = false
    @State private var isCircleIcon = false
    @State private var backgroundImage: UIImage?
    @State private var expandedArticle: Article?
    @AppStorage(DisplayStyleOptions.storageKey(for: .scroll)) private var styleOptions = DisplayStyleOptions()

    @Namespace private var headerNamespace

    private var blurHeightFraction: CGFloat {
        CGFloat(styleOptions.resolvedMediaSize.scrollBlurFraction)
    }

    private var summaryLineSelection: Int {
        styleOptions.resolvedSummaryLineSelection(default: 5)
    }

    private var showsSideButtons: Bool {
        styleOptions.showActionBar ?? true
    }

    private var showsFeedName: Bool {
        styleOptions.showFeedName ?? false
    }

    private var showsDate: Bool {
        styleOptions.showDate ?? false
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            backgroundLayer
                .frame(width: pageSize.width, height: pageSize.height)
                .clipped()

            ScrollStyleProgressiveBlurView()
                .frame(width: pageSize.width, height: pageSize.height * (isExpanded ? 1.0 : blurHeightFraction))
                .opacity(isExpanded ? 1.0 : 0.6)
                .allowsHitTesting(false)

            if isExpanded {
                Color.black
                    .opacity(0.55)
                    .frame(width: pageSize.width, height: pageSize.height)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }

            Group {
                if isExpanded {
                    ScrollExpandedArticleView(
                        article: expandedArticle ?? article,
                        isFullArticleLoaded: expandedArticle != nil,
                        feedName: feedName,
                        icon: icon,
                        acronymIcon: acronymIcon,
                        isVideoFeed: isVideoFeed,
                        contextInsets: contextInsets,
                        headerNamespace: headerNamespace,
                        onTapToCollapse: onTapContent,
                        onAdvance: onAdvance
                    )
                } else {
                    compactContentLayer
                }
            }
        }
        .task {
            if let loadedFeed = feedManager.feed(forArticle: article) {
                feed = loadedFeed
                feedName = loadedFeed.title
                isVideoFeed = loadedFeed.isVideoFeed || loadedFeed.isXFeed || loadedFeed.isInstagramFeed
                isCircleIcon = loadedFeed.isCircleIcon
                acronymIcon = AcronymIconCache.shared.icon(for: loadedFeed)
                icon = await Iconography.shared.icon(for: loadedFeed)
            }
        }
        // Fetches once per expand/data change; the full `content` blob is too
        // heavy to read from the database on every body evaluation.
        .task(id: isExpanded ? feedManager.dataRevision : -1) {
            guard isExpanded else {
                expandedArticle = nil
                return
            }
            let loaded = await feedManager.loadArticle(byID: article.id)
            guard !Task.isCancelled else { return }
            expandedArticle = loaded ?? article
        }
        .onAppear {
            guard backgroundImage == nil, let urlString = article.imageURL else { return }
            backgroundImage = CachedAsyncImage<EmptyView>.cachedImage(
                for: URL(string: urlString), maxPixelSize: CachedAsyncImage<EmptyView>.maxDisplayPixelSize
            )
        }
        .onDisappear {
            backgroundImage = nil
        }
        .task(id: article.imageURL) {
            guard let urlString = article.imageURL, let url = URL(string: urlString) else { return }
            let image = await CachedAsyncImage<EmptyView>.loadImage(from: url)
            guard !Task.isCancelled, let image else { return }
            let pixelWidth = image.size.width * image.scale
            let pixelHeight = image.size.height * image.scale
            guard pixelWidth > 100 || pixelHeight > 100 else { return }
            withAnimation(.easeOut(duration: 0.3)) {
                backgroundImage = image
            }
        }
    }

    // MARK: Background

    @ViewBuilder
    private var backgroundLayer: some View {
        ZStack {
            iconBackground
            if let backgroundImage {
                Image(uiImage: backgroundImage)
                    .resizable()
                    .scaledToFill()
                    .blur(radius: article.hasSpoiler ? 20 : 0)
                    .transition(.opacity)
                    .debugLayout()
            }
        }
    }

    private var iconBackground: some View {
        let isDark = colorScheme == .dark
        let bgColor = icon?.cardBackgroundColor(isDarkMode: isDark)
            ?? (isDark ? Color(white: 0.15) : Color(white: 0.9))
        return ZStack {
            Rectangle()
                .fill(bgColor)
            if let icon {
                let iconImage = Image(uiImage: icon)
                    .resizable()
                    .aspectRatio(contentMode: isCircleIcon ? .fill : .fit)
                    .frame(width: pageSize.width * 0.5, height: pageSize.width * 0.5)
                Group {
                    if isCircleIcon {
                        iconImage.clipShape(Circle())
                    } else {
                        iconImage
                    }
                }
                .opacity(isDark ? 0.6 : 0.4)
                .offset(y: -pageSize.height * 0.1)
            }
            LinearGradient(
                colors: [bgColor.opacity(0), bgColor],
                startPoint: .center,
                endPoint: .bottom
            )
        }
    }

    // MARK: Compact overlay

    private var compactContentLayer: some View {
        HStack(alignment: .bottom, spacing: 12) {
            compactTextBlock
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
                .onTapGesture { onTapContent() }

            if showsSideButtons {
                ScrollActionButtonsColumn(
                    article: article,
                    icon: icon,
                    acronymIcon: acronymIcon,
                    feedName: feedName,
                    isVideoFeed: isVideoFeed,
                    onOpenFeed: {
                        if let feed, let navigateToFeed {
                            Haptics.impact(.light)
                            navigateToFeed(feed)
                        }
                    },
                    onOpen: { openArticleURL() },
                    onCopy: {
                        Haptics.impact(.light)
                        UIPasteboard.general.string = article.url
                    },
                    onToggleBookmark: {
                        Haptics.impact(.light)
                        feedManager.toggleBookmark(article)
                    },
                    shareURL: URL(string: article.url)
                )
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, showsSideButtons ? 12 : 20)
        .padding(.bottom, 16 + contextInsets.bottom)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }

    private var compactTextBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            if showsFeedName || showsDate {
                HStack(spacing: 6) {
                    if showsFeedName, let feedName {
                        Text(feedName)
                            .fontWeight(.semibold)
                            .lineLimit(1)
                    }
                    if showsFeedName && showsDate && feedName != nil && article.publishedDate != nil {
                        Text("·")
                    }
                    if showsDate, let date = article.publishedDate {
                        RelativeTimeText(date: date)
                    }
                }
                .font(.caption)
                .foregroundStyle(.white.opacity(0.85))
                .shadow(color: .black.opacity(0.6), radius: 3, y: 1)
            }

            Text(article.displayTitle)
                .font(.body.weight(.bold))
                .foregroundStyle(.white)
                .lineLimit(3)
                .multilineTextAlignment(.leading)
                .shadow(color: .black.opacity(0.6), radius: 4, y: 1)
                .matchedGeometryEffect(id: "headerTitle", in: headerNamespace)

            if summaryLineSelection != 0, let summary = article.summary, !summary.isEmpty {
                SummaryText(summary: summary)
                    .font(.body)
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(summaryLineSelection < 0 ? nil : summaryLineSelection)
                    .multilineTextAlignment(.leading)
                    .shadow(color: .black.opacity(0.6), radius: 4, y: 1)
            }
        }
    }

    private func openArticleURL() {
        feedManager.markRead(article)
        if article.isYouTubeURL {
            YouTubeHelper.openInApp(url: article.url)
            return
        }
        if let url = URL(string: article.url) {
            openURL(url)
        }
    }
}
