import SwiftUI
import Hanami

/// Full-screen vertical pager; tap to expand an article, overscroll to navigate.
struct ScrollStyleView: View {

    @Environment(FeedManager.self) var feedManager
    @Environment(\.openURL) private var openURL
    let articles: [Article]
    var onLoadMore: (() -> Void)?

    @AppStorage(DisplayStyleOptions.storageKey(for: .scroll)) private var styleOptions = DisplayStyleOptions()
    @AppStorage("Display.ScrollMarkAsRead") private var globalScrollMarkAsRead = false

    @State private var currentID: ScrollPageID?
    @State private var expandedArticleID: Int64?
    @State private var selectedArticle: Article?
    @State private var contextInsets: EdgeInsets = EdgeInsets()

    private var shouldMarkReadOnSwipe: Bool {
        styleOptions.markReadOnSwipe ?? globalScrollMarkAsRead
    }

    private var visibleArticles: [Article] {
        if !(styleOptions.includeReadItems ?? true) {
            return articles.filter { !$0.isRead }
        }
        return articles
    }

    private var isHorizontal: Bool {
        styleOptions.resolvedScrollDirection == .horizontal
    }

    private var currentPageIndex: Int? {
        guard case .article(let articleID) = currentID else { return nil }
        return visibleArticles.firstIndex { $0.id == articleID }
    }

    var body: some View {
        let pagedArticles = visibleArticles
        Color.clear
            .overlay {
                GeometryReader { geometry in
                    let pageSize = geometry.size

                    ScrollView(isHorizontal ? .horizontal : .vertical, showsIndicators: false) {
                        if isHorizontal {
                            LazyHStack(spacing: 0) {
                                pageContent(for: pagedArticles, pageSize: pageSize)
                            }
                            .scrollTargetLayout()
                        } else {
                            LazyVStack(spacing: 0) {
                                pageContent(for: pagedArticles, pageSize: pageSize)
                            }
                            .scrollTargetLayout()
                        }
                    }
                    .scrollTargetBehavior(.paging)
                    .scrollPosition(id: $currentID, anchor: .center)
                    .scrollDisabled(expandedArticleID != nil)
                    .onChange(of: articles.count, initial: true) { _, _ in
                        if pagedArticles.isEmpty { onLoadMore?() }
                    }
                    .onChange(of: currentID) { oldValue, newValue in
                        if shouldMarkReadOnSwipe,
                           case .article(let articleID) = oldValue,
                           let previousArticle = pagedArticles.first(where: { $0.id == articleID }) {
                            feedManager.markReadOnScroll(previousArticle)
                        }
                        if styleOptions.startExpanded ?? false,
                           case .article(let newArticleID) = newValue {
                            expandedArticleID = newArticleID
                        }
                        loadMoreIfNearEnd(at: newValue, in: pagedArticles)
                    }
                }
                .ignoresSafeArea(.container, edges: .vertical)
            }
            .overlay(alignment: .topTrailing) {
                if (styleOptions.showPageCounter ?? false), !pagedArticles.isEmpty {
                    let index = (currentPageIndex ?? 0) + 1
                    Text("\(index) / \(pagedArticles.count)")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.black.opacity(0.45), in: .capsule)
                        .padding(.top, max(contextInsets.top, 12) + 8)
                        .padding(.trailing, 16)
                        .allowsHitTesting(false)
                }
            }
            .background {
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { contextInsets = proxy.safeAreaInsets }
                        .onChange(of: proxy.safeAreaInsets) { _, new in contextInsets = new }
                }
            }
            .background(Color.black.ignoresSafeArea())
            .compatibleScrollEdgeEffectHidden()
            .navigationDestination(item: $selectedArticle) { article in
                let raw = feedManager.article(byID: article.id) ?? article
                ArticleDetailView(article: raw)
            }
            .onAppear {
                if currentID == nil, let firstArticle = pagedArticles.first {
                    currentID = .article(firstArticle.id)
                    if styleOptions.startExpanded ?? false {
                        expandedArticleID = firstArticle.id
                    }
                }
            }
    }

    @ViewBuilder
    private func pageContent(for pagedArticles: [Article], pageSize: CGSize) -> some View {
        ForEach(pagedArticles) { article in
            ScrollArticlePage(
                article: article,
                pageSize: pageSize,
                contextInsets: contextInsets,
                isExpanded: expandedArticleID == article.id,
                onTapContent: { handleTap(on: article) },
                onAdvance: { advance(from: article, in: pagedArticles) }
            )
            .frame(width: pageSize.width, height: pageSize.height)
            .id(ScrollPageID.article(article.id))
        }
        if !pagedArticles.isEmpty, onLoadMore == nil {
            ScrollEndOfFeedPage(
                pageSize: pageSize,
                onBackToTop: { scrollToTop(in: pagedArticles) }
            )
            .frame(width: pageSize.width, height: pageSize.height)
            .id(ScrollPageID.endOfFeed)
        }
    }

    private func handleTap(on article: Article) {
        if article.isYouTubeURL && ContentOpenMode.opensInReader(article.url) {
            feedManager.markRead(article)
            MediaPresenter.shared.presentYouTube(article)
            return
        }
        if article.isPodcastEpisode {
            feedManager.markRead(article)
            MediaPresenter.shared.presentPodcast(article)
            return
        }
        switch styleOptions.resolvedScrollTapAction {
        case .expand:
            withAnimation(.smooth.speed(2.0)) {
                if expandedArticleID == article.id {
                    expandedArticleID = nil
                } else {
                    feedManager.markRead(article)
                    expandedArticleID = article.id
                }
            }
        case .open:
            feedManager.markRead(article)
            selectedArticle = article
        case .openInBrowser:
            feedManager.markRead(article)
            if let url = URL(string: article.url) {
                openURL(url)
            }
        }
    }

    private func loadMoreIfNearEnd(at pageID: ScrollPageID?, in pagedArticles: [Article]) {
        guard let onLoadMore, case .article(let articleID) = pageID,
              let index = pagedArticles.firstIndex(where: { $0.id == articleID }),
              index >= pagedArticles.count - Self.prefetchPages else { return }
        onLoadMore()
    }

    private static let prefetchPages = 3

    private func scrollToTop(in pagedArticles: [Article]) {
        guard let firstArticle = pagedArticles.first else { return }
        withAnimation(.smooth.speed(2.0)) {
            currentID = .article(firstArticle.id)
        }
    }

    private func advance(from article: Article, in pagedArticles: [Article]) {
        guard let index = pagedArticles.firstIndex(where: { $0.id == article.id }) else { return }
        withAnimation(.smooth.speed(2.0)) {
            expandedArticleID = nil
            if index + 1 < pagedArticles.count {
                currentID = .article(pagedArticles[index + 1].id)
            } else if onLoadMore == nil {
                currentID = .endOfFeed
            }
        }
    }
}

// MARK: - Page identifier

private enum ScrollPageID: Hashable {
    case article(Int64)
    case endOfFeed
}
