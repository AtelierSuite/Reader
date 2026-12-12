import SwiftUI
import Hanami

struct CompactStyleView: View {

    let articles: [Article]
    var onLoadMore: (() -> Void)?
    var headerView: AnyView?
    var usesStackLayout: Bool = false
    @AppStorage(DisplayStyleOptions.storageKey(for: .compact)) private var styleOptions = DisplayStyleOptions()

    private var verticalPadding: CGFloat {
        CGFloat(styleOptions.resolvedCompactRowDensity.verticalPadding)
    }

    private var swapsSwipeActions: Bool {
        styleOptions.swapSwipeActions ?? false
    }

    var body: some View {
        if usesStackLayout {
            stackLayout
        } else {
            listLayout
        }
    }

    private var listLayout: some View {
        List {
            if let headerView {
                headerView
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets())
            }
            ForEach(articles) { article in
                articleRow(article)
                    .swipeActions(edge: .leading) {
                        if swapsSwipeActions {
                            ArticleBookmarkSwipeButton(article: article)
                        } else {
                            ArticleReadSwipeButton(article: article)
                        }
                    }
                    .swipeActions(edge: .trailing) {
                        if swapsSwipeActions {
                            ArticleReadSwipeButton(article: article)
                        } else {
                            ArticleBookmarkSwipeButton(article: article)
                        }
                    }
                    .modifier(MoveToFolderSwipeActionModifier(article: article))
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: verticalPadding, leading: 16, bottom: verticalPadding, trailing: 16))
                    .listRowSpacing(0.0)
                    .listRowSeparator(.hidden, edges: .top)
                    .listRowSeparator(.visible, edges: .bottom)
            }
            if let onLoadMore {
                LoadMoreFooter(action: onLoadMore)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .trackScrollActivity()
        .loadsMoreNearEnd(onLoadMore)
    }

    private var stackLayout: some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: 0) {
                if let headerView {
                    headerView
                }
                ForEach(articles) { article in
                    articleRow(article)
                        .buttonStyle(.plain)
                        .padding(EdgeInsets(top: verticalPadding, leading: 16, bottom: verticalPadding, trailing: 16))
                        // Lazy containers reuse the context menu interaction, which can
                        // present the previously long-pressed item's menu without an
                        // explicit identity.
                        .id(article.id)
                    Divider()
                        .padding(.horizontal, 16)
                }
                if let onLoadMore {
                    LoadMoreFooter(action: onLoadMore)
                }
            }
        }
        .trackScrollActivity()
        .loadsMoreNearEnd(onLoadMore)
    }

    private func articleRow(_ article: Article) -> some View {
        ArticleLink(article: article, label: {
            CompactArticleLabel(article: article)
                .markReadOnScroll(article: article)
                .contentShape(.rect)
        })
        .contextMenu {
            ArticleReadMenuButton(article: article)
            ArticleBookmarkMenuButton(article: article)
            ArticleGoToFeedMenuButton(article: article)
            BookmarkMenuItems(article: article)
        }
    }
}
