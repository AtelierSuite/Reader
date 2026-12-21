import SwiftUI
import Hanami

extension HomeSectionView {

    @discardableResult
    func reloadPreloadedEntries(keepingShownContent: Bool = false, resettingWindow: Bool = false) async -> Bool {
        let entries: [ArticleIDEntry]?
        switch source {
        case .section(let section):
            if let section {
                entries = await feedManager.preloadedArticleEntriesAsync(
                    for: section,
                    requireUnread: hideViewedContent
                )
            } else {
                entries = await feedManager.preloadedArticleEntriesAsync(
                    requireUnread: hideViewedContent
                )
            }
        case .list(let list):
            entries = await feedManager.preloadedArticleEntriesAsync(
                for: list,
                requireUnread: hideViewedContent
            )
        case .topic(let name):
            entries = await feedManager.preloadedArticleEntriesAsync(
                forTopic: name,
                requireUnread: hideViewedContent
            )
        }
        guard let entries, !Task.isCancelled else { return false }
        if entries.isEmpty,
           !window.entries.isEmpty,
           lastLoadedSource == source {
            return false
        }
        let request = window.beginReplacement(
            with: keepingShownContent ? visibility.keepingShownEntries(of: window.entries, in: entries) : entries,
            resetting: resettingWindow
        )
        let fetched = await feedManager.articlesAsync(withPreloadedIDs: request.ids)
        guard window.apply(request, articles: fetched) != nil else { return false }
        if hideViewedContent, visibility.visibleIDs == nil, !window.entries.isEmpty {
            visibility.capture(from: rawArticles, isEnabled: hideViewedContent, isRead: feedManager.isRead)
        }
        return true
    }

    func performRefresh() async {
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
        await feedManager.refreshFeeds(scope: scopeKey, feeds: scopedFeeds)
        await reloadPreloadedEntries()
        withAnimation(.smooth.speed(2.0)) {
            visibility.endRefresh(from: rawArticles, isEnabled: hideViewedContent)
        }
    }

    /// Kicks off a refresh and returns immediately so SwiftUI dismisses the
    /// pull-to-refresh indicator; in-flight progress shows via the toolbar donut.
    /// The source is passed in rather than read from `self` so a stale
    /// `.refreshable` closure captured before a section switch can't kick off
    /// the previous section's refresh.
    func startRefreshWithoutBlocking(source: HomeContentSource) {
        let scope = scopeKey(for: source)
        let feeds = scopedFeeds(for: source)
        let activeScopedState = feedManager.scopedRefreshes[scope] ?? ScopedRefreshState()
        guard !activeScopedState.hasActiveProgress,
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
        Task { @MainActor in
            await feedManager.refreshFeeds(scope: scope, feeds: feeds)
            await reloadPreloadedEntries()
            withAnimation(.smooth.speed(2.0)) {
                visibility.endRefresh(from: rawArticles, isEnabled: hideViewedContent)
            }
        }
    }
}
