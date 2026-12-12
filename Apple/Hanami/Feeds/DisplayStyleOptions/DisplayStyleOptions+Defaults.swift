import Foundation

public nonisolated extension DisplayStyleOptions {

    func resolvedSummaryLines(default defaultLines: Int) -> Int? {
        let value = summaryLines ?? defaultLines
        if value < 0 { return nil }
        return value
    }

    func resolvedSummaryLineSelection(default defaultLines: Int) -> Int {
        summaryLines ?? defaultLines
    }

    var resolvedInboxThumbnailSize: ThumbnailSizeOption {
        thumbnailSize ?? .medium
    }

    var resolvedInboxThumbnailPlacement: ThumbnailPlacementOption {
        thumbnailPlacement ?? .leading
    }

    var resolvedCompactFeedThumbnailSize: ThumbnailSizeOption {
        thumbnailSize ?? .medium
    }

    var resolvedCompactFeedThumbnailPlacement: ThumbnailPlacementOption {
        thumbnailPlacement ?? .trailing
    }

    var resolvedCompactTextSize: CompactTextSizeOption {
        textSize ?? .caption
    }

    var resolvedCompactRowDensity: RowDensityOption {
        rowDensity ?? .standard
    }

    var resolvedCompactTimeFormat: TimeFormatOption {
        timeFormat ?? .relative
    }

    var resolvedTimelineTimeFormat: TimeFormatOption {
        timeFormat ?? .relative
    }

    var resolvedTimelineGrouping: TimelineGroupingOption {
        timelineGrouping ?? .day
    }

    var resolvedTimelineDotColor: TimelineDotColorOption {
        timelineDotColor ?? .accent
    }

    var resolvedFeedBodyMode: FeedBodyModeOption {
        feedBodyMode ?? .summaryOrTitle
    }

    var resolvedFeedImageScale: FeedImageScaleOption {
        feedImageScale ?? .crop
    }

    var resolvedMediaSize: MediaSizeOption {
        mediaSize ?? .medium
    }

    var resolvedFeedImageHeightCap: Int {
        imageHeightCap ?? 420
    }

    func resolvedColumns(default defaultColumns: GridColumnsOption) -> GridColumnsOption {
        columns ?? defaultColumns
    }

    func resolvedImageAspectRatio(default defaultRatio: ImageAspectRatioOption) -> ImageAspectRatioOption {
        imageAspectRatio ?? defaultRatio
    }

    var resolvedGridSpacing: GridSpacingOption {
        gridSpacing ?? .small
    }

    var resolvedGridReadIndicator: ReadIndicatorOption {
        readIndicator ?? .none
    }

    var resolvedMasonryImageShape: MasonryImageShapeOption {
        masonryImageShape ?? .natural
    }

    var resolvedPhotosCaptionSource: CaptionSourceOption {
        captionSource ?? .summaryOrTitle
    }

    var resolvedVideoLayout: VideoLayoutOption {
        videoLayout ?? .edgeToEdge
    }

    var resolvedPodcastTapAction: PodcastTapActionOption {
        podcastTapAction ?? .openEpisode
    }

    var resolvedCardsLeftSwipeAction: CardsLeftSwipeActionOption {
        cardsLeftSwipeAction ?? .skip
    }

    var resolvedCardsUpSwipeAction: CardsUpSwipeActionOption {
        cardsUpSwipeAction ?? .none
    }

    var resolvedCardsOrder: CardsOrderOption {
        cardsOrder ?? .newest
    }

    var resolvedSwipeSensitivity: SwipeSensitivityOption {
        swipeSensitivity ?? .medium
    }

    var resolvedScrollTapAction: ScrollTapActionOption {
        scrollTapAction ?? .expand
    }

    var resolvedScrollDirection: ScrollDirectionOption {
        scrollDirection ?? .vertical
    }
}

public nonisolated extension FeedDisplayStyle {

    var optionsStyle: FeedDisplayStyle {
        switch self {
        case .feedSingle, .feedGrid: .feed
        default: self
        }
    }

    var defaultTitleLines: Int? {
        switch optionsStyle {
        case .inbox:
            #if os(macOS)
            3
            #else
            1
            #endif
        case .compact:
            #if os(macOS)
            1
            #else
            3
            #endif
        case .timeline: 2
        case .feed: 3
        case .feedCompact: 3
        case .magazine: 2
        case .masonry: DisplayStyleOptions.unlimitedLinesValue
        case .video: 2
        case .cards: 4
        default: nil
        }
    }

    var supportsUnlimitedTitleLines: Bool {
        switch optionsStyle {
        case .feed, .masonry: true
        default: false
        }
    }
}
