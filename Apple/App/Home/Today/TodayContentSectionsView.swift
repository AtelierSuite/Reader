import SwiftUI
import Hanami

struct TodayContentSectionsView: View {

    @Environment(TodayManager.self) private var todayManager
    @State private var visibleEpisodes = TodayVisibleEpisodes()

    var body: some View {
        let episodes = visibleEpisodes
        let sections = contentSections(episodes: episodes)
        Group {
            if !todayManager.hasLoadedInitially {
                loadingIndicator
            } else if sections.isEmpty {
                emptyContentView
            } else {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(Array(sections.enumerated()), id: \.element) { index, section in
                        sectionView(section, episodes: episodes)
                        if index < sections.count - 1 {
                            Divider()
                                .todayHorizontalContentPadding()
                        }
                    }
                }
            }
        }
        .background {
            TodayEpisodeReadFilter(visibleEpisodes: $visibleEpisodes)
        }
    }

    private enum ContentSection: Hashable {
        case listenNow
        case watchNow
        case bookmarks
        case recentlyViewed
    }

    private func contentSections(episodes: TodayVisibleEpisodes) -> [ContentSection] {
        var sections: [ContentSection] = []
        if !episodes.podcasts.isEmpty {
            sections.append(.listenNow)
        }
        if !episodes.videos.isEmpty {
            sections.append(.watchNow)
        }
        if !todayManager.bookmarkedArticles.isEmpty {
            sections.append(.bookmarks)
        }
        if !todayManager.recentArticles.isEmpty {
            sections.append(.recentlyViewed)
        }
        return sections
    }

    @ViewBuilder
    private func sectionView(_ section: ContentSection, episodes: TodayVisibleEpisodes) -> some View {
        switch section {
        case .listenNow:
            TodayCardCarousel(
                title: String(localized: "Today.ListenNow", table: "Home"),
                destination: nil,
                articles: episodes.podcasts
            ) { article in
                TodayPodcastCard(article: article)
            }
        case .watchNow:
            TodayCardCarousel(
                title: String(localized: "Today.WatchNow", table: "Home"),
                destination: nil,
                articles: episodes.videos
            )
        case .bookmarks:
            TodayCardCarousel(
                title: String(localized: "Today.Bookmarks", table: "Home"),
                destination: nil,
                articles: todayManager.bookmarkedArticles
            )
        case .recentlyViewed:
            TodayCardCarousel(
                title: String(localized: "Discover.RecentlyAccessed", table: "Feeds"),
                destination: nil,
                articles: todayManager.recentArticles
            )
        }
    }

    private var emptyContentView: some View {
        ContentUnavailableView {
            Label(String(localized: "Today.Empty.Title", table: "Home"), systemImage: "checkmark.circle")
        } description: {
            Text(String(localized: "Today.Empty.Description", table: "Home"))
        }
        .padding(.vertical, 32)
        .todayHorizontalContentPadding(0)
    }

    private var loadingIndicator: some View {
        VStack(spacing: 12) {
            ProgressView()
            Text(String(localized: "Today.Loading", table: "Home"))
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
        .todayHorizontalContentPadding(0)
    }
}
