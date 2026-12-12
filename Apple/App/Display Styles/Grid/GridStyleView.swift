import SwiftUI
import Hanami

struct GridStyleView: View {

    @Environment(FeedManager.self) var feedManager
    let articles: [Article]
    var onLoadMore: (() -> Void)?
    var headerView: AnyView?
    private let articlesWithImages: [Article]
    @AppStorage(DisplayStyleOptions.storageKey(for: .grid)) private var styleOptions = DisplayStyleOptions()

    init(articles: [Article], onLoadMore: (() -> Void)? = nil, headerView: AnyView? = nil) {
        self.articles = articles
        self.onLoadMore = onLoadMore
        self.headerView = headerView
        self.articlesWithImages = articles.filter { $0.imageURL != nil }
    }

    private var gridSpacing: CGFloat {
        CGFloat(styleOptions.resolvedGridSpacing.points)
    }

    private var columns: [GridItem] {
        switch styleOptions.resolvedColumns(default: .three) {
        case .automatic:
            [GridItem(.adaptive(minimum: 110), spacing: gridSpacing)]
        case .two:
            Array(repeating: GridItem(.flexible(), spacing: gridSpacing), count: 2)
        case .three:
            Array(repeating: GridItem(.flexible(), spacing: gridSpacing), count: 3)
        case .four:
            Array(repeating: GridItem(.flexible(), spacing: gridSpacing), count: 4)
        case .five:
            Array(repeating: GridItem(.flexible(), spacing: gridSpacing), count: 5)
        }
    }

    var body: some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: 12) {
                if let headerView {
                    headerView
                }
                LazyVGrid(columns: columns, spacing: gridSpacing) {
                    ForEach(articlesWithImages) { article in
                        ArticleLink(article: article, label: {
                            GridArticleCell(article: article)
                                .markReadOnScroll(article: article)
                        })
                        .buttonStyle(.plain)
                        .contextMenu {
                            ArticleReadMenuButton(article: article)
                            ArticleBookmarkMenuButton(article: article)
                            Divider()
                            ArticleGoToFeedMenuButton(article: article)
                            ArticleShareMenuButton(article: article)
                            BookmarkMenuItems(article: article)
                        }
                    }
                }
                .padding(.horizontal, gridSpacing)
                .padding(.top, headerView == nil ? 12 : 0)
                if let onLoadMore {
                    LoadMoreFooter(action: onLoadMore)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                }
            }
            .padding(.bottom)
        }
        .trackScrollActivity()
        .loadsMoreNearEnd(onLoadMore)
    }
}
