import SwiftUI
import Hanami

/// A miniature of a display style's layout, drawn in the foreground style.
struct DisplayStyleSkeleton: View {

    let style: FeedDisplayStyle

    var body: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(.foreground.opacity(0.12))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(.foreground, lineWidth: 3)
            }
            .overlay {
                layout
                    .padding(9)
            }
            .frame(width: 72, height: 104)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var layout: some View {
        switch style {
        case .inbox: DisplayStyleSkeletonLists.inbox
        case .compact: DisplayStyleSkeletonLists.compact
        case .timeline: DisplayStyleSkeletonLists.timeline
        case .feedCompact: DisplayStyleSkeletonLists.feedCompact
        case .podcast: DisplayStyleSkeletonLists.podcast
        case .feed: DisplayStyleSkeletonPosts.carousel
        case .feedSingle: DisplayStyleSkeletonPosts.single
        case .feedGrid: DisplayStyleSkeletonPosts.grid
        case .photos: DisplayStyleSkeletonPosts.photos
        case .video: DisplayStyleSkeletonPosts.video
        case .magazine: DisplayStyleSkeletonGrids.magazine
        case .masonry: DisplayStyleSkeletonGrids.masonry
        case .grid: DisplayStyleSkeletonGrids.grid
        case .cards: DisplayStyleSkeletonGrids.cards
        case .scroll: DisplayStyleSkeletonGrids.scroll
        }
    }
}

/// The two marks every skeleton is built from: a line of text and a picture.
enum DisplayStyleSkeletonMark {

    static func line(width: CGFloat? = nil, height: CGFloat = 4) -> some View {
        Capsule()
            .frame(width: width, height: height)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    static func picture(cornerRadius: CGFloat = 3) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .opacity(0.45)
    }
}
