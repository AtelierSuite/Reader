import Foundation

public nonisolated enum ThumbnailSizeOption: String, Codable, Sendable, Hashable, CaseIterable {
    case small
    case medium
    case large

    public var inboxDimension: Double {
        switch self {
        case .small: 40
        case .medium: 48
        case .large: 64
        }
    }

    public var compactFeedDimension: Double {
        switch self {
        case .small: 56
        case .medium: 72
        case .large: 96
        }
    }
}

public nonisolated enum ThumbnailPlacementOption: String, Codable, Sendable, Hashable, CaseIterable {
    case leading
    case trailing
    case hidden
}

public nonisolated enum CompactTextSizeOption: String, Codable, Sendable, Hashable, CaseIterable {
    case caption
    case footnote
    case subheadline
}

public nonisolated enum RowDensityOption: String, Codable, Sendable, Hashable, CaseIterable {
    case compact
    case standard
    case comfortable

    public var verticalPadding: Double {
        switch self {
        case .compact: 2
        case .standard: 6
        case .comfortable: 10
        }
    }
}

public nonisolated enum TimeFormatOption: String, Codable, Sendable, Hashable, CaseIterable {
    case relative
    case clock
    case hidden
}

public nonisolated enum TimelineGroupingOption: String, Codable, Sendable, Hashable, CaseIterable {
    case day
    case hour
    case none
}

public nonisolated enum TimelineDotColorOption: String, Codable, Sendable, Hashable, CaseIterable {
    case accent
    case feedIcon
}

public nonisolated enum FeedBodyModeOption: String, Codable, Sendable, Hashable, CaseIterable {
    case summaryOrTitle
    case titleAndSummary
    case titleOnly
}

public nonisolated enum FeedImageScaleOption: String, Codable, Sendable, Hashable, CaseIterable {
    case crop
    case fit
}

public nonisolated enum MediaSizeOption: String, Codable, Sendable, Hashable, CaseIterable {
    case small
    case medium
    case large

    public var carouselHeight: Double {
        switch self {
        case .small: 220
        case .medium: 300
        case .large: 380
        }
    }

    public var gridHeight: Double {
        switch self {
        case .small: 180
        case .medium: 240
        case .large: 320
        }
    }

    public var scrollBlurFraction: Double {
        switch self {
        case .small: 0.35
        case .medium: 0.5
        case .large: 0.65
        }
    }
}

public nonisolated enum GridColumnsOption: String, Codable, Sendable, Hashable, CaseIterable {
    case automatic
    case two
    case three
    case four
    case five

    public var fixedCount: Int? {
        switch self {
        case .automatic: nil
        case .two: 2
        case .three: 3
        case .four: 4
        case .five: 5
        }
    }
}

public nonisolated enum ImageAspectRatioOption: String, Codable, Sendable, Hashable, CaseIterable {
    case wide
    case standard
    case square
    case portrait
    case original

    public var widthToHeightRatio: Double? {
        switch self {
        case .wide: 16.0 / 9.0
        case .standard: 4.0 / 3.0
        case .square: 1.0
        case .portrait: 4.0 / 5.0
        case .original: nil
        }
    }
}

public nonisolated enum GridSpacingOption: String, Codable, Sendable, Hashable, CaseIterable {
    case none
    case small
    case medium

    public var points: Double {
        switch self {
        case .none: 0
        case .small: 2
        case .medium: 4
        }
    }
}

public nonisolated enum ReadIndicatorOption: String, Codable, Sendable, Hashable, CaseIterable {
    case none
    case dim
    case badge
}

public nonisolated enum MasonryImageShapeOption: String, Codable, Sendable, Hashable, CaseIterable {
    case natural
    case uniform
}

public nonisolated enum CaptionSourceOption: String, Codable, Sendable, Hashable, CaseIterable {
    case summaryOrTitle
    case title
    case summary
    case both
}

public nonisolated enum VideoLayoutOption: String, Codable, Sendable, Hashable, CaseIterable {
    case edgeToEdge
    case inset
    case compact
}

public nonisolated enum PodcastTapActionOption: String, Codable, Sendable, Hashable, CaseIterable {
    case openEpisode
    case play
}

public nonisolated enum CardsLeftSwipeActionOption: String, Codable, Sendable, Hashable, CaseIterable {
    case skip
    case bookmark
    case markRead
}

public nonisolated enum CardsUpSwipeActionOption: String, Codable, Sendable, Hashable, CaseIterable {
    case none
    case open
    case bookmark
}

public nonisolated enum CardsOrderOption: String, Codable, Sendable, Hashable, CaseIterable {
    case newest
    case oldest
    case shuffle
}

public nonisolated enum SwipeSensitivityOption: String, Codable, Sendable, Hashable, CaseIterable {
    case low
    case medium
    case high

    public var threshold: Double {
        switch self {
        case .low: 110
        case .medium: 80
        case .high: 55
        }
    }
}

public nonisolated enum ScrollTapActionOption: String, Codable, Sendable, Hashable, CaseIterable {
    case expand
    case open
    case openInBrowser
}

public nonisolated enum ScrollDirectionOption: String, Codable, Sendable, Hashable, CaseIterable {
    case vertical
    case horizontal
}
