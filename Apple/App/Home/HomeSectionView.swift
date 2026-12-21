import SwiftUI
import Hanami

/// Source of articles for `HomeSectionView`. Modeling section, list, and topic
/// together keeps the view type stable across selection changes so safeAreaInset
/// content (the Today tab bar) doesn't get torn down when switching modes.
enum HomeContentSource: Hashable {
    case section(FeedSection?)
    case list(FeedList)
    case topic(String)
}

struct HomeSectionView: View {

    @Environment(FeedManager.self) var feedManager

    let source: HomeContentSource
    let showsListHeader: Bool
    let showsLastUpdated: Bool
    let effectiveStyleBinding: Binding<FeedDisplayStyle?>?
    var leadingHeader: AnyView?

    init(
        source: HomeContentSource,
        showsListHeader: Bool = false,
        showsLastUpdated: Bool = true,
        effectiveStyleBinding: Binding<FeedDisplayStyle?>? = nil,
        leadingHeader: AnyView? = nil
    ) {
        self.source = source
        self.showsListHeader = showsListHeader
        self.showsLastUpdated = showsLastUpdated
        self.effectiveStyleBinding = effectiveStyleBinding
        self.leadingHeader = leadingHeader
    }

    init(section: FeedSection?) {
        self.source = .section(section)
        self.showsListHeader = false
        self.showsLastUpdated = true
        self.effectiveStyleBinding = nil
    }

    init(
        list: FeedList,
        showsListHeader: Bool = false,
        showsLastUpdated: Bool = true,
        effectiveStyleBinding: Binding<FeedDisplayStyle?>? = nil
    ) {
        self.source = .list(list)
        self.showsListHeader = showsListHeader
        self.showsLastUpdated = showsLastUpdated
        self.effectiveStyleBinding = effectiveStyleBinding
    }

    init(topic: String) {
        self.source = .topic(topic)
        self.showsListHeader = false
        self.showsLastUpdated = true
        self.effectiveStyleBinding = nil
    }

    @State private var hasInitializedWindow = false
    @State var window = ArticleWindow()
    @AppStorage("Instagram.HideReels") private var hideInstagramReels: Bool = false
    @State var visibility = ArticleVisibilityTracker()
    @State private var scrollToTopTick: Int = 0
    @State var lastLoadedSource: HomeContentSource?
    @State private var lastLoadedHideViewed: Bool?
    @State private var lastMarkAllReadRevision = 0

    private var markAllReadRevision: Int {
        hideViewedContent ? feedManager.markAllReadRevisions[pageKey, default: 0] : 0
    }

    var hideViewedContent: Bool {
        feedManager.hidesReadContent(onPage: pageKey)
    }

    var section: FeedSection? {
        if case .section(let section) = source { return section }
        return nil
    }

    var list: FeedList? {
        if case .list(let list) = source { return list }
        return nil
    }

    private func filteringReels(_ articles: [Article]) -> [Article] {
        guard hideInstagramReels else { return articles }
        return articles.filter { !$0.url.contains("/reel/") }
    }

    var rawArticles: [Article] {
        filteringReels(window.articles)
    }

    var loadMoreAction: (() -> Void)? {
        window.hasMore ? { loadNextBatch() } : nil
    }

    private func loadNextBatch() {
        Task { await loadBatchesUntilSomethingShows() }
    }

    private func loadBatchesUntilSomethingShows() async {
        while let request = window.beginNextBatch() {
            let fetched = await feedManager.articlesAsync(withPreloadedIDs: request.ids)
            guard let added = window.apply(request, articles: fetched) else { return }
            let batch = filteringReels(added)
            if hideViewedContent {
                if visibility.extend(from: batch, isEnabled: true, isRead: feedManager.isRead) { return }
            } else if !batch.isEmpty {
                return
            }
        }
    }

    var body: some View {
        let shownArticles = visibility.filter(rawArticles, isEnabled: hideViewedContent)
        ArticlesView(
            articles: shownArticles,
            title: title,
            feedKey: feedKey,
            isVideoFeed: isVideoSection,
            isPodcastFeed: isPodcastSection,
            isFeedViewDomain: isFeedViewSection,
            onLoadMore: loadMoreAction,
            onRefresh: { await performRefresh() },
            onMarkAllRead: performMarkAllRead,
            hideReadContent: feedManager.hideReadContentBinding(onPage: pageKey),
            scrollToTopTrigger: scrollToTopTick,
            headerView: headerView,
            effectiveStyleBinding: effectiveStyleBinding
        )
        .refreshable { [source] in
            startRefreshWithoutBlocking(source: source)
        }
        .hideReadContentPrompt(
            isVisible: { [visibility, shownArticles, feedManager] in
                visibility.containsReadContent(shownArticles, isRead: feedManager.isRead)
            }
        ) {
            Task { await hideShownReadContent() }
        }
        .id(source)
        .trackArticleVisibility(
            $visibility,
            hideViewedContent: hideViewedContent,
            rawArticles: { rawArticles }
        )
        .trackBackgroundRefresh(
            $visibility,
            isLoading: feedManager.isLoading,
            hideViewedContent: hideViewedContent,
            rawArticles: { rawArticles }
        )
        .refreshPromptOverlay(isVisible: visibility.hasPendingRefresh) {
            acceptPendingRefresh()
        }
        .task(id: PreloadKey(
            source: source,
            revision: feedManager.dataRevision,
            markAllReadRevision: markAllReadRevision,
            hideViewed: hideViewedContent
        )) {
            let sourceChanged = lastLoadedSource != source
            let readRevision = markAllReadRevision
            let markedAllRead = readRevision != lastMarkAllReadRevision
            let hideViewedChanged = lastLoadedHideViewed != hideViewedContent
            let isFreshLoad = sourceChanged || hideViewedChanged || markedAllRead || !hasInitializedWindow
            guard await reloadPreloadedEntries(keepingShownContent: !isFreshLoad, resettingWindow: isFreshLoad) else { return }
            if Task.isCancelled { return }
            if markedAllRead { visibility = ArticleVisibilityTracker() }
            if isFreshLoad {
                visibility.capture(from: rawArticles, isEnabled: hideViewedContent, isRead: feedManager.isRead)
                hasInitializedWindow = true
            }
            lastLoadedSource = source
            lastMarkAllReadRevision = readRevision
            lastLoadedHideViewed = hideViewedContent
        }
    }

}

extension HomeSectionView {
    func hideShownReadContent() async {
        feedManager.flushDebouncedReads()
        await reloadPreloadedEntries(resettingWindow: true)
        withAnimation(.smooth.speed(2.0)) {
            visibility.capture(from: rawArticles, isEnabled: hideViewedContent, isRead: feedManager.isRead)
        }
        scrollToTopTick &+= 1
    }

    func acceptPendingRefresh() {
        withAnimation(.smooth.speed(2.0)) {
            visibility.acceptPendingRefresh()
        }
        scrollToTopTick &+= 1
    }

}

private struct PreloadKey: Hashable {
    let source: HomeContentSource
    let revision: Int
    let markAllReadRevision: Int
    let hideViewed: Bool
}
