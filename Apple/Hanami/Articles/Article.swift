import Foundation

public nonisolated struct Article: Identifiable, Hashable, Sendable {
    public let id: Int64
    public let feedID: Int64
    public var title: String
    /// A user-supplied replacement for `title`, set from Bookmarks. The original
    /// stays in `title` so it can always be restored.
    public var customTitle: String?
    public var url: String
    public var author: String?
    public var summary: String?
    public var content: String?
    public var imageURL: String?
    /// All image URLs for Instagram carousel posts.
    public var carouselImageURLs: [String] = []
    public var publishedDate: Date?
    public var isRead: Bool
    public var isBookmarked: Bool
    public var audioURL: String?
    public var duration: Int?
    public var score: Int? = nil
    public var commentCount: Int? = nil
    public var filmMetadata: LetterboxdFilmMetadata? = nil
    /// Saved into Bookmarks from another app via the share extension rather
    /// than originating from a subscribed feed.
    public var isExternalBookmark: Bool = false

    public init(
        id: Int64,
        feedID: Int64,
        title: String,
        customTitle: String? = nil,
        url: String,
        author: String? = nil,
        summary: String? = nil,
        content: String? = nil,
        imageURL: String? = nil,
        carouselImageURLs: [String] = [],
        publishedDate: Date? = nil,
        isRead: Bool = false,
        isBookmarked: Bool = false,
        audioURL: String? = nil,
        duration: Int? = nil,
        score: Int? = nil,
        commentCount: Int? = nil,
        filmMetadata: LetterboxdFilmMetadata? = nil,
        isExternalBookmark: Bool = false
    ) {
        self.id = id
        self.feedID = feedID
        self.title = title
        self.customTitle = customTitle
        self.url = url
        self.author = author
        self.summary = summary
        self.content = content
        self.imageURL = imageURL
        self.carouselImageURLs = carouselImageURLs
        self.publishedDate = publishedDate
        self.isRead = isRead
        self.isBookmarked = isBookmarked
        self.audioURL = audioURL
        self.duration = duration
        self.score = score
        self.commentCount = commentCount
        self.filmMetadata = filmMetadata
        self.isExternalBookmark = isExternalBookmark
    }

    public var displayTitle: String {
        guard let customTitle, !customTitle.isEmpty else { return title }
        return customTitle
    }

    public var hasLink: Bool {
        !url.isEmpty && URL(string: url) != nil
    }

    public var isYouTubeURL: Bool {
        let lowered = url.lowercased()
        return lowered.contains("youtube.com") || lowered.contains("youtu.be")
    }

    public var isXPostURL: Bool {
        guard let parsed = URL(string: url) else { return false }
        return XProvider.isXPostURL(parsed)
    }

    public var isInstagramPostURL: Bool {
        guard let parsed = URL(string: url) else { return false }
        return InstagramProvider.isInstagramPostURL(parsed)
    }

    public var isBlueskyPostURL: Bool {
        guard let parsed = URL(string: url) else { return false }
        return BlueskyProvider.isBlueskyPostURL(parsed)
    }

    public var hasSpoiler: Bool {
        summary?.contains("{{SPOILER}}") == true
    }

    public var spoilerLabel: String? {
        guard let summary,
              let startRange = summary.range(of: "{{SPOILER}}"),
              let endRange = summary.range(of: "{{/SPOILER}}", range: startRange.upperBound..<summary.endIndex) else {
            return nil
        }
        let inner = String(summary[startRange.upperBound..<endRange.lowerBound])
        let firstLine = inner.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).first
        let label = firstLine.map(String.init)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return label.isEmpty ? nil : label
    }

    public var isPodcastEpisode: Bool {
        audioURL != nil
    }

    /// X serves video post thumbnails from dedicated paths, so the image URL
    /// alone identifies posts with playable video. GIF posts
    /// (`tweet_video_thumb`) are excluded because they autoplay.
    public var hasXVideoThumbnail: Bool {
        guard let imageURL else { return false }
        return imageURL.contains("ext_tw_video_thumb")
            || imageURL.contains("amplify_video_thumb")
    }

    /// Filters out placeholder summaries (e.g. "Comments" from Hacker News).
    public var hasMeaningfulSummary: Bool {
        guard let summary else { return false }
        return summary.count >= 20
    }

    public var hasEngagementStats: Bool {
        score != nil || commentCount != nil
    }

    public var usesPortraitPosterLayout: Bool {
        filmMetadata != nil || LetterboxdDialect.isPortraitPosterURL(imageURL)
    }

    public var formattedEngagementStats: String? {
        var parts: [String] = []
        if let score {
            parts.append(String(localized: "Engagement.Points \(score)", table: "Articles"))
        }
        if let commentCount {
            parts.append(String(localized: "Engagement.Comments \(commentCount)", table: "Articles"))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
