import SwiftUI
import Hanami

struct CardView: View {

    @Environment(FeedManager.self) var feedManager
    @Environment(\.colorScheme) private var colorScheme
    let article: Article
    let onSwipedLeft: () -> Void
    let onSwipedRight: () -> Void
    var onSwipedUp: (() -> Void)?
    @AppStorage(DisplayStyleOptions.storageKey(for: .cards)) private var styleOptions = DisplayStyleOptions()

    @State private var offset: CGSize = .zero
    @State private var hasPassedThreshold = false
    @State private var isDismissing = false
    @State private var icon: UIImage?
    @State private var cardImage: UIImage?
    @State private var shouldCenterImage = false
    @State private var isCircleIcon = false
    @State private var feed: Feed?

    private var swipeThreshold: CGFloat {
        CGFloat(styleOptions.resolvedSwipeSensitivity.threshold)
    }

    private var swapsDirections: Bool {
        styleOptions.swapSwipeActions ?? false
    }

    private var leftSwipeAction: CardsLeftSwipeActionOption {
        styleOptions.resolvedCardsLeftSwipeAction
    }

    private var upSwipeAction: CardsUpSwipeActionOption {
        styleOptions.resolvedCardsUpSwipeAction
    }

    private var rotation: Double {
        Double(offset.width) / 20.0
    }

    private var swipeProgress: Double {
        min(abs(offset.width) / Double(swipeThreshold), 1.0)
    }

    private var upSwipeProgress: Double {
        guard upSwipeAction != .none, offset.height < 0, abs(offset.height) > abs(offset.width) else { return 0 }
        return min(abs(offset.height) / Double(swipeThreshold), 1.0)
    }

    private var cardTextColor: Color {
        colorScheme == .dark ? .white : .black
    }

    private var skipLocalizationLabel: String {
        if article.isPodcastEpisode {
            return String(localized: "Cards.ListenLater", table: "Articles")
        }
        if article.isYouTubeURL {
            return String(localized: "Cards.WatchLater", table: "Articles")
        }
        return String(localized: "Cards.ReadLater", table: "Articles")
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottomLeading) {
                iconCardBackground(geometry: geometry)

                if let cardImage {
                    Color.clear
                        .overlay(alignment: shouldCenterImage ? .center : .top) {
                            Image(uiImage: cardImage)
                                .resizable()
                                .scaledToFill()
                                .blur(radius: article.hasSpoiler ? 20 : 0)
                                .debugLayout()
                        }
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                        .transition(.opacity)

                    ProgressiveBlurView()
                        .frame(height: geometry.size.height * 0.5)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }

                swipeIndicators

                VStack(alignment: .leading, spacing: 8) {
                    Spacer()

                    if let feed {
                        HStack(spacing: 6) {
                            FeedIcon(feed: feed, size: 20)
                            Text(feed.title)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(cardTextColor)
                                .lineLimit(1)
                        }
                    }

                    Text(article.displayTitle)
                        .font(.system(.title, weight: .bold))
                        .fontWidth(.condensed)
                        .foregroundStyle(cardTextColor)
                        .lineLimit(styleOptions.resolvedTitleLines(for: .cards) ?? 4)
                        .multilineTextAlignment(.leading)

                    if (styleOptions.summaryLines ?? 2) > 0, let summary = article.summary, !summary.isEmpty {
                        SummaryText(summary: summary)
                            .font(.subheadline)
                            .foregroundStyle(cardTextColor.secondary)
                            .lineLimit(2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(24)
            }
            .clipShape(.rect(cornerRadius: 24))
            .contentShape(.hoverEffect, .rect(cornerRadius: 24))
            .hoverEffect(.highlight)
            .shadow(color: .black.opacity(0.2), radius: 8, y: 4)
            .offset(x: offset.width, y: offset.height * 0.3)
            .rotationEffect(.degrees(rotation))
            .opacity(isDismissing ? 0 : 1)
            .gesture(
                DragGesture()
                    .onChanged { value in
                        offset = value.translation
                        let horizontalPast = abs(value.translation.width) >= swipeThreshold
                        let verticalPast = upSwipeAction != .none
                            && value.translation.height <= -swipeThreshold
                            && abs(value.translation.height) > abs(value.translation.width)
                        let pastThreshold = horizontalPast || verticalPast
                        if pastThreshold != hasPassedThreshold {
                            hasPassedThreshold = pastThreshold
                            Haptics.impact(.light)
                        }
                    }
                    .onEnded { value in
                        hasPassedThreshold = false
                        handleSwipeEnd(translation: value.translation)
                    }
            )
        }
        .task {
            if let feed = feedManager.feed(forArticle: article) {
                self.feed = feed
                shouldCenterImage = CenteredImageDomains.shouldCenterImage(feedDomain: feed.domain)
                isCircleIcon = feed.isCircleIcon
                icon = await Iconography.shared.icon(for: feed)
            }
        }
        .task(id: article.imageURL) {
            guard let imageURL = article.imageURL, let url = URL(string: imageURL) else { return }
            let image = await CachedAsyncImage<EmptyView>.loadImage(from: url)
            guard !Task.isCancelled, let image else { return }
            let pixelWidth = image.size.width * image.scale
            let pixelHeight = image.size.height * image.scale
            guard pixelWidth > 100 || pixelHeight > 100 else { return }
            withAnimation(.easeOut(duration: 0.3)) {
                cardImage = image
            }
        }
    }

    @ViewBuilder
    private func iconCardBackground(geometry: GeometryProxy) -> some View {
        let isDark = colorScheme == .dark
        let bgColor = icon?.cardBackgroundColor(isDarkMode: isDark)
            ?? (isDark ? Color(white: 0.15) : Color(white: 0.9))

        ZStack {
            Rectangle()
                .fill(bgColor)

            if let icon {
                let iconImage = Image(uiImage: icon)
                    .resizable()
                    .aspectRatio(contentMode: isCircleIcon ? .fill : .fit)
                    .frame(width: geometry.size.width * 0.4,
                           height: geometry.size.width * 0.4)
                Group {
                    if isCircleIcon {
                        iconImage.clipShape(Circle())
                    } else {
                        iconImage
                    }
                }
                .opacity(isDark ? 0.6 : 0.4)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .offset(y: -geometry.size.height * 0.1)
            }

            LinearGradient(
                colors: [bgColor.opacity(0), bgColor],
                startPoint: .init(x: 0.5, y: 0.5),
                endPoint: .bottom
            )
        }
        .frame(width: geometry.size.width, height: geometry.size.height)
    }

    private var secondaryIndicatorSpec: (label: String, systemImage: String, color: Color) {
        switch leftSwipeAction {
        case .skip:
            (skipLocalizationLabel, "eye.slash.fill", .red)
        case .bookmark:
            (String(localized: "Article.Bookmark", table: "Articles"), "bookmark.fill", .orange)
        case .markRead:
            (String(localized: "Cards.MarkRead", table: "Articles"), "envelope.open.fill", .blue)
        }
    }

    private var swipeIndicators: some View {
        let primarySpec = (
            label: String(localized: "Cards.MarkRead", table: "Articles"),
            systemImage: "envelope.open.fill",
            color: Color.blue
        )
        let secondarySpec = secondaryIndicatorSpec
        let rightSpec = swapsDirections ? secondarySpec : primarySpec
        let leftSpec = swapsDirections ? primarySpec : secondarySpec
        let isVerticalUp = upSwipeProgress > 0 && abs(offset.height) > abs(offset.width)
        return ZStack {
            swipeIndicatorOverlay(
                label: rightSpec.label,
                systemImage: rightSpec.systemImage,
                color: rightSpec.color,
                alignment: .topLeading,
                opacity: !isVerticalUp && offset.width > 0 ? swipeProgress : 0
            )

            swipeIndicatorOverlay(
                label: leftSpec.label,
                systemImage: leftSpec.systemImage,
                color: leftSpec.color,
                alignment: .topTrailing,
                opacity: !isVerticalUp && offset.width < 0 ? swipeProgress : 0
            )

            if upSwipeAction != .none {
                let upLabel = upSwipeAction == .bookmark
                    ? String(localized: "Article.Bookmark", table: "Articles")
                    : String(localized: "StyleOption.Action.Open", table: "Articles")
                let upSymbol = upSwipeAction == .bookmark ? "bookmark.fill" : "arrow.up.forward.square"
                swipeIndicatorOverlay(
                    label: upLabel,
                    systemImage: upSymbol,
                    color: upSwipeAction == .bookmark ? .orange : .green,
                    alignment: .bottom,
                    opacity: isVerticalUp ? upSwipeProgress : 0
                )
            }
        }
    }

    private func swipeIndicatorOverlay(
        label: String,
        systemImage: String,
        color: Color,
        alignment: Alignment,
        opacity: Double
    ) -> some View {
        RoundedRectangle(cornerRadius: 24)
            .stroke(color, lineWidth: 8)
            .overlay(
                Label(label, systemImage: systemImage)
                    .font(.title2)
                    .fontWeight(.bold)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(color, in: .capsule)
                    .padding(16),
                alignment: alignment
            )
            .opacity(opacity)
    }

    private func handleSwipeEnd(translation: CGSize) {
        let threshold = swipeThreshold
        if upSwipeAction != .none,
           translation.height < -threshold,
           abs(translation.height) > abs(translation.width) {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) {
                offset = .zero
            }
            onSwipedUp?()
            return
        }
        if abs(translation.width) > threshold {
            let direction: CGFloat = translation.width > 0 ? 500 : -500
            let isRightSwipe = translation.width > 0
            let callback: () -> Void
            if swapsDirections {
                callback = isRightSwipe ? onSwipedLeft : onSwipedRight
            } else {
                callback = isRightSwipe ? onSwipedRight : onSwipedLeft
            }
            withAnimation(.easeOut(duration: 0.3)) {
                offset = CGSize(width: direction, height: translation.height)
                isDismissing = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                withAnimation(.smooth.speed(2.0)) {
                    callback()
                }
                offset = .zero
                isDismissing = false
            }
        } else {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
                offset = .zero
            }
        }
    }
}
