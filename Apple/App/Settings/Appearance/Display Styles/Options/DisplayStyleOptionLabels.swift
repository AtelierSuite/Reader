import Foundation
import Hanami

extension ThumbnailSizeOption {
    var localizedName: String {
        switch self {
        case .small: String(localized: "StyleOption.Size.Small", table: "Articles")
        case .medium: String(localized: "StyleOption.Size.Medium", table: "Articles")
        case .large: String(localized: "StyleOption.Size.Large", table: "Articles")
        }
    }
}

extension ThumbnailPlacementOption {
    var localizedName: String {
        switch self {
        case .leading: String(localized: "StyleOption.Placement.Leading", table: "Articles")
        case .trailing: String(localized: "StyleOption.Placement.Trailing", table: "Articles")
        case .hidden: String(localized: "StyleOption.Hidden", table: "Articles")
        }
    }
}

extension CompactTextSizeOption {
    var localizedName: String {
        switch self {
        case .caption: String(localized: "StyleOption.Size.Small", table: "Articles")
        case .footnote: String(localized: "StyleOption.Size.Medium", table: "Articles")
        case .subheadline: String(localized: "StyleOption.Size.Large", table: "Articles")
        }
    }
}

extension RowDensityOption {
    var localizedName: String {
        switch self {
        case .compact: String(localized: "StyleOption.Density.Compact", table: "Articles")
        case .standard: String(localized: "StyleOption.Density.Standard", table: "Articles")
        case .comfortable: String(localized: "StyleOption.Density.Comfortable", table: "Articles")
        }
    }
}

extension TimeFormatOption {
    var localizedName: String {
        switch self {
        case .relative: String(localized: "StyleOption.Time.Relative", table: "Articles")
        case .clock: String(localized: "StyleOption.Time.Clock", table: "Articles")
        case .hidden: String(localized: "StyleOption.Hidden", table: "Articles")
        }
    }
}

extension TimelineGroupingOption {
    var localizedName: String {
        switch self {
        case .day: String(localized: "StyleOption.Grouping.Day", table: "Articles")
        case .hour: String(localized: "StyleOption.Grouping.Hour", table: "Articles")
        case .none: String(localized: "StyleOption.None", table: "Articles")
        }
    }
}

extension TimelineDotColorOption {
    var localizedName: String {
        switch self {
        case .accent: String(localized: "StyleOption.DotColor.Accent", table: "Articles")
        case .feedIcon: String(localized: "StyleOption.DotColor.FeedIcon", table: "Articles")
        }
    }
}

extension FeedBodyModeOption {
    var localizedName: String {
        switch self {
        case .summaryOrTitle: String(localized: "StyleOption.Body.SummaryOrTitle", table: "Articles")
        case .titleAndSummary: String(localized: "StyleOption.Body.TitleAndSummary", table: "Articles")
        case .titleOnly: String(localized: "StyleOption.Body.TitleOnly", table: "Articles")
        }
    }
}

extension FeedImageScaleOption {
    var localizedName: String {
        switch self {
        case .crop: String(localized: "StyleOption.ImageScale.Crop", table: "Articles")
        case .fit: String(localized: "StyleOption.ImageScale.Fit", table: "Articles")
        }
    }
}

extension MediaSizeOption {
    var localizedName: String {
        switch self {
        case .small: String(localized: "StyleOption.Size.Small", table: "Articles")
        case .medium: String(localized: "StyleOption.Size.Medium", table: "Articles")
        case .large: String(localized: "StyleOption.Size.Large", table: "Articles")
        }
    }
}

extension GridColumnsOption {
    var localizedName: String {
        switch self {
        case .automatic: String(localized: "StyleOption.Automatic", table: "Articles")
        case .two: 2.formatted()
        case .three: 3.formatted()
        case .four: 4.formatted()
        case .five: 5.formatted()
        }
    }
}

extension ImageAspectRatioOption {
    var localizedName: String {
        switch self {
        case .wide: "16:9"
        case .standard: "4:3"
        case .square: "1:1"
        case .portrait: "4:5"
        case .original: String(localized: "StyleOption.AspectRatio.Original", table: "Articles")
        }
    }
}

extension GridSpacingOption {
    var localizedName: String {
        switch self {
        case .none: String(localized: "StyleOption.None", table: "Articles")
        case .small: String(localized: "StyleOption.Size.Small", table: "Articles")
        case .medium: String(localized: "StyleOption.Size.Medium", table: "Articles")
        }
    }
}

extension ReadIndicatorOption {
    var localizedName: String {
        switch self {
        case .none: String(localized: "StyleOption.None", table: "Articles")
        case .dim: String(localized: "StyleOption.ReadIndicator.Dim", table: "Articles")
        case .badge: String(localized: "StyleOption.ReadIndicator.Badge", table: "Articles")
        }
    }
}

extension MasonryImageShapeOption {
    var localizedName: String {
        switch self {
        case .natural: String(localized: "StyleOption.ImageShape.Natural", table: "Articles")
        case .uniform: String(localized: "StyleOption.ImageShape.Uniform", table: "Articles")
        }
    }
}

extension CaptionSourceOption {
    var localizedName: String {
        switch self {
        case .summaryOrTitle: String(localized: "StyleOption.Body.SummaryOrTitle", table: "Articles")
        case .title: String(localized: "StyleOption.Body.TitleOnly", table: "Articles")
        case .summary: String(localized: "StyleOption.Caption.Summary", table: "Articles")
        case .both: String(localized: "StyleOption.Body.TitleAndSummary", table: "Articles")
        }
    }
}

extension VideoLayoutOption {
    var localizedName: String {
        switch self {
        case .edgeToEdge: String(localized: "StyleOption.VideoLayout.EdgeToEdge", table: "Articles")
        case .inset: String(localized: "StyleOption.VideoLayout.Inset", table: "Articles")
        case .compact: String(localized: "StyleOption.Density.Compact", table: "Articles")
        }
    }
}

extension PodcastTapActionOption {
    var localizedName: String {
        switch self {
        case .openEpisode: String(localized: "StyleOption.PodcastTap.OpenEpisode", table: "Articles")
        case .play: String(localized: "StyleOption.PodcastTap.Play", table: "Articles")
        }
    }
}

extension CardsLeftSwipeActionOption {
    var localizedName: String {
        switch self {
        case .skip: String(localized: "StyleOption.CardsSwipe.Skip", table: "Articles")
        case .bookmark: String(localized: "StyleOption.CardsSwipe.Bookmark", table: "Articles")
        case .markRead: String(localized: "StyleOption.CardsSwipe.MarkRead", table: "Articles")
        }
    }
}

extension CardsUpSwipeActionOption {
    var localizedName: String {
        switch self {
        case .none: String(localized: "StyleOption.None", table: "Articles")
        case .open: String(localized: "StyleOption.Action.Open", table: "Articles")
        case .bookmark: String(localized: "StyleOption.CardsSwipe.Bookmark", table: "Articles")
        }
    }
}

extension CardsOrderOption {
    var localizedName: String {
        switch self {
        case .newest: String(localized: "StyleOption.Order.Newest", table: "Articles")
        case .oldest: String(localized: "StyleOption.Order.Oldest", table: "Articles")
        case .shuffle: String(localized: "StyleOption.Order.Shuffle", table: "Articles")
        }
    }
}

extension SwipeSensitivityOption {
    var localizedName: String {
        switch self {
        case .low: String(localized: "StyleOption.Sensitivity.Low", table: "Articles")
        case .medium: String(localized: "StyleOption.Size.Medium", table: "Articles")
        case .high: String(localized: "StyleOption.Sensitivity.High", table: "Articles")
        }
    }
}

extension ScrollTapActionOption {
    var localizedName: String {
        switch self {
        case .expand: String(localized: "StyleOption.ScrollTap.Expand", table: "Articles")
        case .open: String(localized: "StyleOption.Action.Open", table: "Articles")
        case .openInBrowser: String(localized: "StyleOption.ScrollTap.OpenInBrowser", table: "Articles")
        }
    }
}

extension ScrollDirectionOption {
    var localizedName: String {
        switch self {
        case .vertical: String(localized: "StyleOption.Direction.Vertical", table: "Articles")
        case .horizontal: String(localized: "StyleOption.Direction.Horizontal", table: "Articles")
        }
    }
}
