import SwiftUI
import Hanami

struct DisplayStyleOptionsControls: View {

    let style: FeedDisplayStyle

    var body: some View {
        switch style.optionsStyle {
        case .inbox:
            InboxStyleOptionsView()
        case .compact:
            CompactStyleOptionsView()
        case .timeline:
            TimelineStyleOptionsView()
        case .feed:
            FeedStyleOptionsView()
        case .feedCompact:
            CompactFeedStyleOptionsView()
        case .magazine:
            MagazineStyleOptionsView()
        case .masonry:
            MasonryStyleOptionsView()
        case .grid:
            GridStyleOptionsView()
        case .photos:
            PhotosStyleOptionsView()
        case .video:
            VideoStyleOptionsView()
        case .podcast:
            PodcastStyleOptionsView()
        case .cards:
            CardsStyleOptionsView()
        case .scroll:
            ScrollStyleOptionsView()
        default:
            if style.defaultTitleLines != nil {
                DisplayStyleTitleLinesPicker(style: style)
            }
        }
    }
}
