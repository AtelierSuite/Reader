import SwiftUI
import Hanami

struct MagazineStyleView: View {

    @Environment(FeedManager.self) var feedManager
    let articles: [Article]
    var onLoadMore: (() -> Void)?
    var headerView: AnyView?
    @AppStorage(DisplayStyleOptions.storageKey(for: .magazine)) private var styleOptions = DisplayStyleOptions()

    private var columns: [GridItem] {
        switch styleOptions.resolvedColumns(default: .two) {
        case .automatic:
            [GridItem(.adaptive(minimum: 160), spacing: 12)]
        case .two:
            Array(repeating: GridItem(.flexible(), spacing: 12), count: 2)
        case .three:
            Array(repeating: GridItem(.flexible(), spacing: 12), count: 3)
        case .four, .five:
            Array(repeating: GridItem(.flexible(), spacing: 12), count: 4)
        }
    }

    var body: some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: 12) {
                if let headerView {
                    headerView
                }
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(articles) { article in
                        ArticleLink(article: article, label: {
                            MagazineArticleCard(article: article)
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
                .padding(.horizontal, 16)
                .padding(.top, headerView == nil ? 12 : 0)
                if let onLoadMore {
                    LoadMoreFooter(action: onLoadMore)
                        .padding(.horizontal, 16)
                }
            }
            .padding(.bottom)
        }
        .trackScrollActivity()
        .loadsMoreNearEnd(onLoadMore)
    }
}
