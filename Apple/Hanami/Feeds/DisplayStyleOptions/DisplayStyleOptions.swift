import Foundation

public nonisolated struct DisplayStyleOptions: Equatable, Sendable {

    public static let titleLineChoices = 1...5
    public static let unlimitedLinesValue = 0

    public var titleLines: Int?
    public var summaryLines: Int?
    public var showAuthor: Bool?
    public var showFeedName: Bool?
    public var showFeedIcon: Bool?
    public var showDate: Bool?
    public var showUnreadDot: Bool?
    public var showActionBar: Bool?
    public var dimReadItems: Bool?
    public var swapSwipeActions: Bool?
    public var showFeaturedFirst: Bool?
    public var showThumbnail: Bool?
    public var thumbnailSize: ThumbnailSizeOption?
    public var thumbnailPlacement: ThumbnailPlacementOption?
    public var textSize: CompactTextSizeOption?
    public var rowDensity: RowDensityOption?
    public var timeFormat: TimeFormatOption?
    public var timelineGrouping: TimelineGroupingOption?
    public var timelineDotColor: TimelineDotColorOption?
    public var feedBodyMode: FeedBodyModeOption?
    public var feedImageScale: FeedImageScaleOption?
    public var mediaSize: MediaSizeOption?
    public var imageHeightCap: Int?
    public var columns: GridColumnsOption?
    public var imageAspectRatio: ImageAspectRatioOption?
    public var gridSpacing: GridSpacingOption?
    public var readIndicator: ReadIndicatorOption?
    public var overlayText: Bool?
    public var masonryImageShape: MasonryImageShapeOption?
    public var captionSource: CaptionSourceOption?
    public var useCardLayout: Bool?
    public var videoLayout: VideoLayoutOption?
    public var showDurationBadge: Bool?
    public var showDownloadButton: Bool?
    public var podcastTapAction: PodcastTapActionOption?
    public var cardsLeftSwipeAction: CardsLeftSwipeActionOption?
    public var cardsUpSwipeAction: CardsUpSwipeActionOption?
    public var cardsOrder: CardsOrderOption?
    public var includeReadItems: Bool?
    public var swipeSensitivity: SwipeSensitivityOption?
    public var persistentSkip: Bool?
    public var scrollTapAction: ScrollTapActionOption?
    public var scrollDirection: ScrollDirectionOption?
    public var showPageCounter: Bool?
    public var startExpanded: Bool?
    public var markReadOnSwipe: Bool?

    public init(titleLines: Int? = nil) {
        self.titleLines = titleLines
    }

    public static func storageKey(for style: FeedDisplayStyle) -> String {
        "Display.StyleOptions.\(style.optionsStyle.rawValue)"
    }

    public static func stored(
        for style: FeedDisplayStyle, in defaults: UserDefaults = .standard
    ) -> DisplayStyleOptions {
        defaults.string(forKey: storageKey(for: style)).flatMap(DisplayStyleOptions.init(rawValue:))
            ?? DisplayStyleOptions()
    }

    public func save(for style: FeedDisplayStyle, in defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: Self.storageKey(for: style))
    }

    public func resolvedTitleLines(for style: FeedDisplayStyle) -> Int? {
        guard let defaultTitleLines = style.defaultTitleLines else { return nil }
        if (titleLines ?? defaultTitleLines) == Self.unlimitedLinesValue {
            return nil
        }
        return titleLines ?? defaultTitleLines
    }

    public func resolvedTitleLineSelection(for style: FeedDisplayStyle) -> Int? {
        guard let defaultTitleLines = style.defaultTitleLines else { return nil }
        return titleLines ?? defaultTitleLines
    }

    public mutating func setTitleLines(_ lines: Int, for style: FeedDisplayStyle) {
        titleLines = lines == style.defaultTitleLines ? nil : lines
    }
}
