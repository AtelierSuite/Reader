import Foundation

nonisolated extension DisplayStyleOptions: RawRepresentable {

    private struct Payload: Codable {
        var titleLines: Int?
        var summaryLines: Int?
        var showAuthor: Bool?
        var showFeedName: Bool?
        var showFeedIcon: Bool?
        var showDate: Bool?
        var showUnreadDot: Bool?
        var showActionBar: Bool?
        var dimReadItems: Bool?
        var swapSwipeActions: Bool?
        var showFeaturedFirst: Bool?
        var showThumbnail: Bool?
        var thumbnailSize: ThumbnailSizeOption?
        var thumbnailPlacement: ThumbnailPlacementOption?
        var textSize: CompactTextSizeOption?
        var rowDensity: RowDensityOption?
        var timeFormat: TimeFormatOption?
        var timelineGrouping: TimelineGroupingOption?
        var timelineDotColor: TimelineDotColorOption?
        var feedBodyMode: FeedBodyModeOption?
        var feedImageScale: FeedImageScaleOption?
        var mediaSize: MediaSizeOption?
        var imageHeightCap: Int?
        var columns: GridColumnsOption?
        var imageAspectRatio: ImageAspectRatioOption?
        var gridSpacing: GridSpacingOption?
        var readIndicator: ReadIndicatorOption?
        var overlayText: Bool?
        var masonryImageShape: MasonryImageShapeOption?
        var captionSource: CaptionSourceOption?
        var useCardLayout: Bool?
        var videoLayout: VideoLayoutOption?
        var showDurationBadge: Bool?
        var showDownloadButton: Bool?
        var podcastTapAction: PodcastTapActionOption?
        var cardsLeftSwipeAction: CardsLeftSwipeActionOption?
        var cardsUpSwipeAction: CardsUpSwipeActionOption?
        var cardsOrder: CardsOrderOption?
        var includeReadItems: Bool?
        var swipeSensitivity: SwipeSensitivityOption?
        var persistentSkip: Bool?
        var scrollTapAction: ScrollTapActionOption?
        var scrollDirection: ScrollDirectionOption?
        var showPageCounter: Bool?
        var startExpanded: Bool?
        var markReadOnSwipe: Bool?
    }

    public init?(rawValue: String) {
        guard let payload = try? JSONDecoder().decode(Payload.self, from: Data(rawValue.utf8)) else { return nil }
        if let storedTitleLines = payload.titleLines {
            if storedTitleLines == Self.unlimitedLinesValue {
                titleLines = Self.unlimitedLinesValue
            } else {
                titleLines = min(max(storedTitleLines, Self.titleLineChoices.lowerBound), Self.titleLineChoices.upperBound)
            }
        }
        summaryLines = payload.summaryLines
        showAuthor = payload.showAuthor
        showFeedName = payload.showFeedName
        showFeedIcon = payload.showFeedIcon
        showDate = payload.showDate
        showUnreadDot = payload.showUnreadDot
        showActionBar = payload.showActionBar
        dimReadItems = payload.dimReadItems
        swapSwipeActions = payload.swapSwipeActions
        showFeaturedFirst = payload.showFeaturedFirst
        showThumbnail = payload.showThumbnail
        thumbnailSize = payload.thumbnailSize
        thumbnailPlacement = payload.thumbnailPlacement
        textSize = payload.textSize
        rowDensity = payload.rowDensity
        timeFormat = payload.timeFormat
        timelineGrouping = payload.timelineGrouping
        timelineDotColor = payload.timelineDotColor
        feedBodyMode = payload.feedBodyMode
        feedImageScale = payload.feedImageScale
        mediaSize = payload.mediaSize
        imageHeightCap = payload.imageHeightCap
        columns = payload.columns
        imageAspectRatio = payload.imageAspectRatio
        gridSpacing = payload.gridSpacing
        readIndicator = payload.readIndicator
        overlayText = payload.overlayText
        masonryImageShape = payload.masonryImageShape
        captionSource = payload.captionSource
        useCardLayout = payload.useCardLayout
        videoLayout = payload.videoLayout
        showDurationBadge = payload.showDurationBadge
        showDownloadButton = payload.showDownloadButton
        podcastTapAction = payload.podcastTapAction
        cardsLeftSwipeAction = payload.cardsLeftSwipeAction
        cardsUpSwipeAction = payload.cardsUpSwipeAction
        cardsOrder = payload.cardsOrder
        includeReadItems = payload.includeReadItems
        swipeSensitivity = payload.swipeSensitivity
        persistentSkip = payload.persistentSkip
        scrollTapAction = payload.scrollTapAction
        scrollDirection = payload.scrollDirection
        showPageCounter = payload.showPageCounter
        startExpanded = payload.startExpanded
        markReadOnSwipe = payload.markReadOnSwipe
    }

    public var rawValue: String {
        let payload = Payload(
            titleLines: titleLines,
            summaryLines: summaryLines,
            showAuthor: showAuthor,
            showFeedName: showFeedName,
            showFeedIcon: showFeedIcon,
            showDate: showDate,
            showUnreadDot: showUnreadDot,
            showActionBar: showActionBar,
            dimReadItems: dimReadItems,
            swapSwipeActions: swapSwipeActions,
            showFeaturedFirst: showFeaturedFirst,
            showThumbnail: showThumbnail,
            thumbnailSize: thumbnailSize,
            thumbnailPlacement: thumbnailPlacement,
            textSize: textSize,
            rowDensity: rowDensity,
            timeFormat: timeFormat,
            timelineGrouping: timelineGrouping,
            timelineDotColor: timelineDotColor,
            feedBodyMode: feedBodyMode,
            feedImageScale: feedImageScale,
            mediaSize: mediaSize,
            imageHeightCap: imageHeightCap,
            columns: columns,
            imageAspectRatio: imageAspectRatio,
            gridSpacing: gridSpacing,
            readIndicator: readIndicator,
            overlayText: overlayText,
            masonryImageShape: masonryImageShape,
            captionSource: captionSource,
            useCardLayout: useCardLayout,
            videoLayout: videoLayout,
            showDurationBadge: showDurationBadge,
            showDownloadButton: showDownloadButton,
            podcastTapAction: podcastTapAction,
            cardsLeftSwipeAction: cardsLeftSwipeAction,
            cardsUpSwipeAction: cardsUpSwipeAction,
            cardsOrder: cardsOrder,
            includeReadItems: includeReadItems,
            swipeSensitivity: swipeSensitivity,
            persistentSkip: persistentSkip,
            scrollTapAction: scrollTapAction,
            scrollDirection: scrollDirection,
            showPageCounter: showPageCounter,
            startExpanded: startExpanded,
            markReadOnSwipe: markReadOnSwipe
        )
        let data = (try? JSONEncoder().encode(payload)) ?? Data("{}".utf8)
        return String(decoding: data, as: UTF8.self)
    }
}
