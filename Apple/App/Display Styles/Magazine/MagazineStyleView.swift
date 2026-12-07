import SwiftUI
import Hanami

struct MagazineStyleView: View {

    @Environment(FeedManager.self) var feedManager
    let articles: [Article]
    var onLoadMore: (() -> Void)?
    var headerView: AnyView?

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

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
        .environment(\.hideScrolledAwayContent, nil)
    }
}
