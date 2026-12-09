import SwiftUI
import Hanami

/// A content list's display style and what its page can show, for the
/// editor that changes it.
struct BrowserDisplayStyleOptions {

    var displayStyle: Binding<FeedDisplayStyle>
    var hasImages: Bool
    var showsTimeline: Bool = true
    var showsVideo: Bool = true
    var showsPodcast: Bool = false
    var showsCards: Bool = true
    var showsScroll: Bool = true
    var pageTitle: String = ""
    var previewArticles: [Article] = []
    var allowedStyles: [FeedDisplayStyle]?

    var availableStyles: [FeedDisplayStyle] {
        let styles = FeedDisplayStyleSection.allCases.flatMap(\.styles).filter(isAvailable)
        guard let allowedStyles else { return styles }
        return styles.filter(allowedStyles.contains)
    }

    private func isAvailable(_ style: FeedDisplayStyle) -> Bool {
        if style.requiresImages && !hasImages { return false }
        switch style {
        case .timeline: return showsTimeline
        case .video: return showsVideo
        case .podcast: return showsPodcast
        case .cards: return showsCards
        case .scroll: return showsScroll
        default: return true
        }
    }
}
