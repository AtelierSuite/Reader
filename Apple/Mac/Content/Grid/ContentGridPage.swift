import Hanami
import SwiftUI

/// The grid styles, which fill the page instead of sitting beside the reader;
/// content opens full width, as it does from Today.
struct ContentGridPage: View {

    let location: BrowserLocation
    let style: FeedDisplayStyle
    let feedManager: FeedManager
    let actions: TodayActions
    let revisions: WindowDataRevisions
    @State private var articles: [Article] = []
    @State private var allArticles: [Article] = []
    @State private var presentation = ContentPresentation()
    @State private var presentedLocation: BrowserLocation?
    @State private var queryLimit = ContentQuery.pageSize
    @State private var revealsNextBatchAfterLoad = false

    var body: some View {
        Group {
            if style == .scroll {
                ContentScrollPager(articles: articles) { article in item(article) }
            } else {
                ScrollView {
                    content
                        .padding(20)
                }
            }
        }
        .overlay {
            if articles.isEmpty {
                ContentEmptyStateView()
            }
        }
        .environment(feedManager)
        .task(id: "\(location.persistenceToken)|\(revisions.dataRevision)|\(queryLimit)") {
            if presentedLocation != location {
                ContentQuery.resetLimit(for: location)
            }
            let settings = currentSettings
            let loaded = await ContentQuery(feedManager: feedManager).loadArticles(for: location)
            guard !Task.isCancelled else { return }
            if presentedLocation == location {
                presentation.absorb(loaded, isRead: feedManager.isRead, settings: settings)
            } else {
                presentedLocation = location
                presentation.begin(with: loaded, isRead: feedManager.isRead, settings: settings)
            }
            allArticles = loaded
            articles = presentation.present(loaded)
            #if DEBUG && ATELIER_SCREENSHOTS
            if !articles.isEmpty { ScreenshotWindow.staged() }
            #endif
            queryLimit = ContentQuery.limit(for: location)
            if revealsNextBatchAfterLoad, presentation.canLoadMore(loaded) {
                presentation.loadMore(of: loaded)
                articles = presentation.present(loaded)
            }
            revealsNextBatchAfterLoad = false
        }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in
            restartIfSettingsChanged()
        }
        .onReceive(NotificationCenter.default.publisher(for: FeedManager.pagePreferencesDidChangeNotification)) { _ in
            restartIfSettingsChanged()
        }
    }

    private static let prefetchItems = 12

    private var currentSettings: ContentPresentation.Settings {
        .current(for: location, in: feedManager)
    }

    private func restartIfSettingsChanged() {
        guard presentation.settings != currentSettings else { return }
        presentation.begin(with: allArticles, isRead: feedManager.isRead, settings: currentSettings)
        articles = presentation.present(allArticles)
    }

    private func loadMoreIfNearEnd(_ article: Article) {
        guard articles.suffix(Self.prefetchItems).contains(where: { $0.id == article.id }) else { return }
        guard presentation.canLoadMore(allArticles) else {
            if ContentQuery.raiseLimitIfFilled(for: location, loadedCount: allArticles.count) {
                revealsNextBatchAfterLoad = true
                queryLimit = ContentQuery.limit(for: location)
            }
            return
        }
        presentation.loadMore(of: allArticles)
        articles = presentation.present(allArticles)
    }

    @ViewBuilder
    private var content: some View {
        switch style {
        case .masonry:
            ContentMasonryGrid(articles: articles) { article in item(article) }
        case .cards:
            LazyVGrid(columns: [GridItem(.adaptive(minimum: minimumWidth), spacing: spacing)], spacing: spacing) {
                ForEach(articles) { article in
                    item(article)
                        .aspectRatio(ContentImmersiveTile.cardAspectRatio, contentMode: .fit)
                }
            }
        default:
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: minimumWidth), spacing: spacing, alignment: .top)],
                spacing: spacing
            ) {
                ForEach(articles) { article in item(article) }
            }
        }
    }

    private func item(_ article: Article) -> some View {
        ContentGridCell(
            article: article,
            style: style,
            feedManager: feedManager,
            actions: actions,
            onAppear: { loadMoreIfNearEnd(article) }
        )
    }

    private var minimumWidth: CGFloat {
        switch style {
        case .photos: 150
        case .grid, .podcast: 170
        case .video: 260
        case .magazine: 280
        case .cards: 260
        default: 340
        }
    }

    private var spacing: CGFloat {
        switch style {
        case .photos: 3
        case .cards: 24
        default: 18
        }
    }
}
