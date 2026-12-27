import SwiftUI
import Hanami

struct CardsStyleView: View {

    @Environment(FeedManager.self) var feedManager
    let articles: [Article]
    var onLoadMore: (() -> Void)?
    var onRefresh: (() async -> Void)?
    @AppStorage(DisplayStyleOptions.storageKey(for: .cards)) private var styleOptions = DisplayStyleOptions()

    private struct SwipeHistoryEntry {
        let articleID: Int64
        let didMarkRead: Bool
        let didBookmark: Bool
        let movedToEnd: Bool
    }

    @State private var deckOrderIDs: [Int64]?
    @State private var selectedArticle: Article?
    @State private var dismissedIDs: Set<Int64> = []
    @State private var swipeHistory: [SwipeHistoryEntry] = []
    @State private var isRefreshing = false

    private static let prefetchCards = 5

    private var articlesByID: [Int64: Article] {
        Dictionary(uniqueKeysWithValues: articles.map { ($0.id, $0) })
    }

    private var visibleCards: [Article] {
        guard let deckOrderIDs else { return [] }
        let lookup = articlesByID
        var cards: [Article] = []
        for articleID in deckOrderIDs {
            guard !dismissedIDs.contains(articleID),
                  let article = lookup[articleID] else { continue }
            cards.append(article)
            if cards.count == 2 { break }
        }
        return cards
    }

    private var remainingCardCount: Int {
        guard let deckOrderIDs else { return .max }
        return deckOrderIDs.reduce(0) { count, articleID in
            dismissedIDs.contains(articleID) ? count : count + 1
        }
    }

    private var hasAvailableCards: Bool {
        if styleOptions.includeReadItems ?? false {
            return !articles.isEmpty
        }
        return articles.contains { !$0.isRead }
    }

    var body: some View {
        let cards = visibleCards
        return ZStack(alignment: .topTrailing) {
            ZStack {
                if cards.isEmpty {
                    ContentUnavailableView {
                        Label(String(localized: "Cards.Empty.Title", table: "Articles"),
                              systemImage: "rectangle.stack")
                    } description: {
                        Text(String(localized: "Cards.Empty.Description", table: "Articles"))
                    } actions: {
                        if hasAvailableCards {
                            Button {
                                Task {
                                    isRefreshing = true
                                    await onRefresh?()
                                    withAnimation(.smooth.speed(2.0)) {
                                        rebuildDeck()
                                    }
                                    isRefreshing = false
                                }
                            } label: {
                                Label(
                                    String(localized: "Cards.StartOver", table: "Articles"),
                                    systemImage: "arrow.counterclockwise"
                                )
                            }
                            .buttonStyle(.bordered)
                            .disabled(isRefreshing)
                        }
                    }
                } else {
                    ForEach(Array(cards.enumerated().reversed()),
                            id: \.element.id) { index, article in
                        ArticleLink(article: article, onNavigate: {
                            selectedArticle = $0
                        }, marksRead: false, label: {
                            CardView(
                                article: article,
                                onSwipedLeft: {
                                    handleSecondarySwipe(on: article)
                                },
                                onSwipedRight: {
                                    handlePrimarySwipe(on: article)
                                },
                                onSwipedUp: {
                                    handleUpSwipe(on: article)
                                }
                            )
                        })
                        .buttonStyle(.plain)
                        .scaleEffect(1.0 - CGFloat(index) * 0.04)
                        .offset(y: CGFloat(index) * 8)
                        .allowsHitTesting(index == 0)
                        .transition(.asymmetric(insertion: .opacity, removal: .identity))
                    }
                }
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if !swipeHistory.isEmpty {
                Button {
                    undoLastSwipe()
                } label: {
                    Label(String(localized: "Cards.Undo", table: "Articles"), systemImage: "arrow.uturn.backward")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: .capsule)
                }
                .buttonStyle(.plain)
                .padding(.top, 8)
                .padding(.trailing, 20)
                .transition(.scale.combined(with: .opacity))
            }
        }
        .navigationDestination(item: $selectedArticle) { article in
            let raw = feedManager.article(byID: article.id) ?? article
            ArticleDetailView(article: raw, marksReadOnAppear: false)
        }
        .browserOverlayPage(item: $selectedArticle) { article in
            BrowserPageIdentity(
                title: feedManager.feed(forArticle: article)?.title ?? article.displayTitle,
                subtitle: article.displayTitle,
                contentTitle: article.displayTitle,
                symbolName: "doc.text"
            )
        }
        .onAppear {
            if deckOrderIDs == nil {
                rebuildDeck()
            }
        }
        .onChange(of: styleOptions.includeReadItems) { _, _ in
            rebuildDeck()
        }
        .onChange(of: styleOptions.cardsOrder) { _, _ in
            rebuildDeck()
        }
        .onChange(of: articles.count) { oldCount, newCount in
            guard newCount > oldCount, deckOrderIDs != nil else { return }
            let includeRead = styleOptions.includeReadItems ?? false
            let existing = Set(deckOrderIDs ?? [])
            let appended = articles.dropFirst(oldCount)
                .filter { (includeRead || !$0.isRead) && !existing.contains($0.id) }
                .map(\.id)
            deckOrderIDs?.append(contentsOf: appended)
            if remainingCardCount == 0 { onLoadMore?() }
        }
        .onChange(of: remainingCardCount, initial: true) { _, remaining in
            if remaining < Self.prefetchCards { onLoadMore?() }
        }
    }

    private func rebuildDeck() {
        dismissedIDs.removeAll()
        swipeHistory.removeAll()
        let includeRead = styleOptions.includeReadItems ?? false
        var filtered = articles.filter { includeRead || !$0.isRead }.map(\.id)
        switch styleOptions.resolvedCardsOrder {
        case .newest:
            break
        case .oldest:
            filtered.reverse()
        case .shuffle:
            filtered.shuffle()
        }
        deckOrderIDs = filtered
    }

    private func handlePrimarySwipe(on article: Article) {
        let wasRead = feedManager.isRead(article)
        if !wasRead {
            feedManager.markRead(article)
        }
        dismissedIDs.insert(article.id)
        swipeHistory.append(
            SwipeHistoryEntry(
                articleID: article.id,
                didMarkRead: !wasRead,
                didBookmark: false,
                movedToEnd: false
            )
        )
    }

    private func handleSecondarySwipe(on article: Article) {
        switch styleOptions.resolvedCardsLeftSwipeAction {
        case .skip:
            if styleOptions.persistentSkip ?? false, var order = deckOrderIDs,
               let index = order.firstIndex(of: article.id) {
                order.remove(at: index)
                order.append(article.id)
                deckOrderIDs = order
                swipeHistory.append(
                    SwipeHistoryEntry(
                        articleID: article.id,
                        didMarkRead: false,
                        didBookmark: false,
                        movedToEnd: true
                    )
                )
            } else {
                dismissedIDs.insert(article.id)
                swipeHistory.append(
                    SwipeHistoryEntry(
                        articleID: article.id,
                        didMarkRead: false,
                        didBookmark: false,
                        movedToEnd: false
                    )
                )
            }
        case .bookmark:
            let wasBookmarked = feedManager.isBookmarked(article)
            if !wasBookmarked {
                feedManager.toggleBookmark(article)
            }
            dismissedIDs.insert(article.id)
            swipeHistory.append(
                SwipeHistoryEntry(
                    articleID: article.id,
                    didMarkRead: false,
                    didBookmark: !wasBookmarked,
                    movedToEnd: false
                )
            )
        case .markRead:
            handlePrimarySwipe(on: article)
        }
    }

    private func handleUpSwipe(on article: Article) {
        switch styleOptions.resolvedCardsUpSwipeAction {
        case .none:
            break
        case .open:
            selectedArticle = article
        case .bookmark:
            Haptics.impact(.light)
            feedManager.toggleBookmark(article)
        }
    }

    private func undoLastSwipe() {
        guard let lastEntry = swipeHistory.popLast() else { return }
        Haptics.impact(.light)
        withAnimation(.smooth.speed(2.0)) {
            if lastEntry.movedToEnd, var order = deckOrderIDs,
               let index = order.lastIndex(of: lastEntry.articleID) {
                order.remove(at: index)
                let insertPosition = order.firstIndex { !dismissedIDs.contains($0) } ?? 0
                order.insert(lastEntry.articleID, at: insertPosition)
                deckOrderIDs = order
            } else {
                dismissedIDs.remove(lastEntry.articleID)
            }
            if let article = articlesByID[lastEntry.articleID] {
                if lastEntry.didMarkRead, feedManager.isRead(article) {
                    feedManager.toggleRead(article)
                }
                if lastEntry.didBookmark, feedManager.isBookmarked(article) {
                    feedManager.toggleBookmark(article)
                }
            }
        }
    }
}
