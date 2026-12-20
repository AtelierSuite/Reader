import SwiftUI
import Hanami

struct FeedArticlesView: View {

    @Environment(FeedManager.self) var feedManager
    @Environment(\.dismiss) var dismiss
    @Environment(\.scenePhase) private var scenePhase
    let feed: Feed

    @AppStorage("App.StartupInProgress") private var startupInProgress = false
    @State private var reloadGeneration = 0
    @State private var hasInitializedWindow = false
    @State private var window = ArticleWindow()
    @AppStorage("Instagram.HideReels") private var hideReels: Bool = false
    @State private var visibility = ArticleVisibilityTracker()
    @State private var isScopedRefreshActive = false
    @State private var scrollToTopTick: Int = 0
    @State private var effectiveDisplayStyle: FeedDisplayStyle?
    @State private var prominentColors: [Color] = []
    @State private var undatedTail: [Article] = []
    @State private var lastLoadedFeedID: Int64?
    @State private var lastLoadedHideViewed: Bool?
    @State private var lastMarkAllReadRevision = 0

    private var markAllReadRevision: Int {
        hideViewedContent ? feedManager.markAllReadRevisions[pageKey, default: 0] : 0
    }

    private var waitingForFeedData: Bool {
        scenePhase != .active || isScopedRefreshActive
            || (startupInProgress && !feedManager.isLoading)
            || feedManager.refreshingFeedIDs.contains(feed.id)
            || feedManager.pendingRefreshFeedIDs.contains(feed.id)
    }

    private var pageKey: String {
        feedManager.pageKey(for: currentFeed)
    }

    private var hideViewedContent: Bool {
        feedManager.hidesReadContent(onPage: pageKey)
    }

    private var currentFeed: Feed {
        feedManager.feedsByID[feed.id] ?? feed
    }

    private var feedExists: Bool {
        feedManager.feedsByID[feed.id] != nil
    }

    private var scopeKey: String { "feed.\(feed.id)" }

    private var scopedRefreshState: ScopedRefreshState {
        feedManager.scopedRefreshes[scopeKey] ?? ScopedRefreshState()
    }

    private var loadMoreAction: (() -> Void)? {
        window.hasMore ? { loadNextBatch() } : nil
    }

    private func filteringReels(_ articles: [Article]) -> [Article] {
        guard hideReels && feed.isInstagramFeed else { return articles }
        return articles.filter { !$0.url.contains("/reel/") }
    }

    private var rawArticles: [Article] {
        filteringReels(window.hasMore ? window.articles : window.articles + undatedTail)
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
        if hideViewedContent, !window.hasMore, !window.isLoadingMore {
            visibility.extend(from: filteringReels(undatedTail), isEnabled: true, isRead: feedManager.isRead)
        }
    }

    private func refreshUndatedTail() {
        undatedTail = feedManager.undatedArticles(for: feed)
    }

    var styleSupportsRichHeader: Bool {
        effectiveDisplayStyle?.supportsRichHeader ?? true
    }

    var body: some View {
        let shownArticles = visibility.filter(rawArticles, isEnabled: hideViewedContent)
        ArticlesView(
            articles: shownArticles,
            isLoadingContent: !hasInitializedWindow || waitingForFeedData,
            title: currentFeed.title,
            subtitle: nil,
            feedKey: String(feed.id),
            isVideoFeed: feed.isVideoFeed,
            isPodcastFeed: feed.isPodcast,
            preferredStyle: feed.preferredDisplayStyle,
            isFeedViewDomain: feed.isFeedViewDomain,
            isFeedCompactViewDomain: feed.isFeedCompactViewDomain,
            isTimelineViewDomain: feed.isTimelineViewDomain,
            onLoadMore: loadMoreAction,
            onRefresh: {
                await performRefresh()
            },
            onMarkAllRead: {
                feedManager.markAllRead(feed: feed)
            },
            hideReadContent: feedManager.hideReadContentBinding(onPage: pageKey),
            scrollToTopTrigger: scrollToTopTick,
            headerView: AnyView(
                FeedHeaderView(feed: currentFeed)
            ),
            additionalLeadingToolbar: isScopedRefreshActive ? AnyView(
                ScopedRefreshDonut(scope: scopeKey)
            ) : nil,
            effectiveStyleBinding: $effectiveDisplayStyle
        )
        .trackScopedRefreshActivity(scope: scopeKey, isActive: $isScopedRefreshActive)
        .environment(\.feedBackgroundColors, prominentColors)
        .environment(\.currentFeedID, feed.id)
        .animation(.smooth.speed(2.0), value: styleSupportsRichHeader)
        .refreshable {
            log("FeedArticlesView", ".refreshable triggered id=\(feed.id)")
            await performRefresh()
        }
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
        .hideReadContentPrompt(
            isVisible: { [visibility, shownArticles, feedManager] in
                visibility.containsReadContent(shownArticles, isRead: feedManager.isRead)
            }
        ) {
            Task { await hideShownReadContent() }
        }
        .task(id: feed.id) {
            await loadProminentColors()
        }
        .onChange(of: feedManager.iconRevision) {
            Task { await loadProminentColors() }
        }
        .task(id: FeedPreloadKey(
            feedID: feed.id,
            revision: feedManager.dataRevision,
            markAllReadRevision: markAllReadRevision,
            reloadGeneration: reloadGeneration,
            hideViewed: hideViewedContent
        )) {
            let feedChanged = lastLoadedFeedID != feed.id
            let readRevision = markAllReadRevision
            let markedAllRead = readRevision != lastMarkAllReadRevision
            let hideViewedChanged = lastLoadedHideViewed != hideViewedContent
            let isFreshLoad = feedChanged || hideViewedChanged || markedAllRead || !hasInitializedWindow
            await reloadPreloadedEntries(keepingShownContent: !isFreshLoad, resettingWindow: isFreshLoad)
            if Task.isCancelled { return }
            if markedAllRead { visibility = ArticleVisibilityTracker() }
            if isFreshLoad {
                visibility.capture(from: rawArticles, isEnabled: hideViewedContent, isRead: feedManager.isRead)
                hasInitializedWindow = true
            }
            lastLoadedFeedID = feed.id
            lastMarkAllReadRevision = readRevision
            lastLoadedHideViewed = hideViewedContent
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, rawArticles.isEmpty, hasInitializedWindow else { return }
            hasInitializedWindow = false
            reloadGeneration += 1
        }
        .onChange(of: feedExists) { _, exists in
            if !exists { dismiss() }
        }
    }

}

extension FeedArticlesView {

    func reloadPreloadedEntries(keepingShownContent: Bool = false, resettingWindow: Bool = false) async {
        let entries = await feedManager.preloadedArticleEntriesAsync(
            for: feed,
            requireUnread: hideViewedContent
        )
        if Task.isCancelled { return }
        if entries.isEmpty, keepingShownContent || !hideViewedContent,
           !window.entries.isEmpty, lastLoadedFeedID == feed.id {
            return
        }
        refreshUndatedTail()
        let request = window.beginReplacement(
            with: keepingShownContent ? visibility.keepingShownEntries(of: window.entries, in: entries) : entries,
            resetting: resettingWindow
        )
        let fetched = await feedManager.articlesAsync(withPreloadedIDs: request.ids)
        guard !Task.isCancelled, window.apply(request, articles: fetched) != nil else { return }
        if hideViewedContent, visibility.visibleIDs == nil, !window.entries.isEmpty {
            visibility.capture(from: rawArticles, isEnabled: hideViewedContent, isRead: feedManager.isRead)
        }
    }

    func performRefresh() async {
        log("FeedArticlesView", "performRefresh id=\(feed.id) title=\(feed.title) scopeActive=\(scopedRefreshState.hasActiveProgress)")
        guard !scopedRefreshState.hasActiveProgress,
              !feedManager.hasActiveRefreshProgress else { return }
        feedManager.flushDebouncedReads()
        withAnimation(.smooth.speed(2.0)) {
            visibility.beginRefresh(
                from: rawArticles,
                isEnabled: hideViewedContent,
                recaptureVisible: true,
                isRead: feedManager.isRead
            )
        }
        await feedManager.refreshFeeds(
            scope: scopeKey,
            feeds: [feed],
            skipImagePreload: false,
            runNLP: true
        )
        await reloadPreloadedEntries()
        withAnimation(.smooth.speed(2.0)) {
            visibility.endRefresh(from: rawArticles, isEnabled: hideViewedContent)
        }
        log("FeedArticlesView", "performRefresh end id=\(feed.id)")
    }

    func acceptPendingRefresh() {
        withAnimation(.smooth.speed(2.0)) {
            visibility.acceptPendingRefresh()
        }
        scrollToTopTick &+= 1
    }

    func hideShownReadContent() async {
        feedManager.flushDebouncedReads()
        await reloadPreloadedEntries(resettingWindow: true)
        withAnimation(.smooth.speed(2.0)) {
            visibility.capture(from: rawArticles, isEnabled: hideViewedContent, isRead: feedManager.isRead)
        }
        scrollToTopTick &+= 1
    }

    func loadProminentColors() async {
        let image = await Iconography.shared.icon(for: currentFeed)
        let source: UIImage? = image ?? currentFeed.acronymIcon.flatMap { UIImage(data: $0) }
        prominentColors = source?.prominentColors ?? []
    }
}

private struct FeedPreloadKey: Hashable {
    let feedID: Int64
    let revision: Int
    let markAllReadRevision: Int
    let reloadGeneration: Int
    let hideViewed: Bool
}
