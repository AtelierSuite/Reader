import SwiftUI
import Hanami

struct MasonryStyleView: View {

    @Environment(FeedManager.self) var feedManager
    let articles: [Article]
    var onLoadMore: (() -> Void)?
    var headerView: AnyView?
    @AppStorage(DisplayStyleOptions.storageKey(for: .masonry)) private var styleOptions = DisplayStyleOptions()
    @State private var containerWidth: CGFloat = 0

    private static let spacing: CGFloat = 12

    init(articles: [Article], onLoadMore: (() -> Void)? = nil, headerView: AnyView? = nil) {
        self.articles = articles
        self.onLoadMore = onLoadMore
        self.headerView = headerView
    }

    private var columnCount: Int {
        switch styleOptions.resolvedColumns(default: .two) {
        case .automatic:
            return containerWidth <= 0 ? 2 : min(max(Int(containerWidth / 180), 2), 4)
        case .two:
            return 2
        case .three:
            return 3
        case .four, .five:
            return 4
        }
    }

    private var columns: [[Article]] {
        let count = columnCount
        var buckets: [[Article]] = Array(repeating: [], count: count)
        var heights: [Double] = Array(repeating: 0, count: count)
        let isUniform = styleOptions.resolvedMasonryImageShape == .uniform
        let minRatio = isUniform ? 0.8 : 0.55
        let maxRatio = isUniform ? 1.25 : 1.6

        for article in articles {
            let shortestIndex = heights.enumerated().min(by: { $0.element < $1.element })?.offset ?? 0
            buckets[shortestIndex].append(article)
            let cachedRatio = article.imageURL.flatMap { ImageAspectRatioCache.shared.aspectRatio(for: $0) }
            let clampedRatio = min(max(Double(cachedRatio ?? 1.0), minRatio), maxRatio)
            heights[shortestIndex] += (1.0 / clampedRatio) + 0.3
        }
        return buckets
    }

    var body: some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: Self.spacing) {
                if let headerView {
                    headerView
                }
                HStack(alignment: .top, spacing: Self.spacing) {
                    ForEach(Array(columns.enumerated()), id: \.offset) { _, columnArticles in
                        LazyVStack(spacing: Self.spacing) {
                            ForEach(columnArticles) { article in
                                ArticleLink(article: article, label: {
                                    MasonryArticleCard(article: article)
                                        .markReadOnScroll(article: article)
                                })
                                .buttonStyle(.plain)
                                .contextMenu {
                                    ArticleReadMenuButton(article: article)
                                    ArticleBookmarkMenuButton(article: article)
                                    ArticleGoToFeedMenuButton(article: article)
                                    BookmarkMenuItems(article: article)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .top)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, headerView == nil ? 12 : 0)
                if let onLoadMore {
                    LoadMoreFooter(action: onLoadMore)
                        .padding(.horizontal, 16)
                }
            }
            .padding(.bottom)
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            if abs(containerWidth - newWidth) > 4 {
                containerWidth = newWidth
            }
        }
        .trackScrollActivity()
        .loadsMoreNearEnd(onLoadMore)
    }
}
