import SwiftUI
import Hanami

struct VideoStyleView: View {

    @Environment(FeedManager.self) var feedManager
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    let articles: [Article]
    var onLoadMore: (() -> Void)?
    var headerView: AnyView?
    @AppStorage(DisplayStyleOptions.storageKey(for: .video)) private var styleOptions = DisplayStyleOptions()

    private var usesMultiColumn: Bool {
        horizontalSizeClass == .regular && styleOptions.resolvedVideoLayout != .compact
    }

    var body: some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: 12) {
                if let headerView {
                    headerView
                }
                if usesMultiColumn {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 300), spacing: 16, alignment: .top)],
                        spacing: 16
                    ) {
                        ForEach(articles) { article in
                            videoCardLink(for: article)
                        }
                    }
                    .padding(.horizontal, 16)
                } else {
                    ForEach(articles) { article in
                        videoCardLink(for: article)
                            .padding(.bottom, 8)
                    }
                }
                if let onLoadMore {
                    LoadMoreFooter(action: onLoadMore)
                        .padding(.horizontal, 16)
                }
            }
            .padding(.top, headerView == nil ? 12 : 0)
            .padding(.bottom)
        }
        .trackScrollActivity()
        .loadsMoreNearEnd(onLoadMore)
    }

    private func videoCardLink(for article: Article) -> some View {
        ArticleLink(article: article, label: {
            VideoArticleCard(article: article)
                .markReadOnScroll(article: article)
        })
        .buttonStyle(.plain)
        .contentShape(.rect)
        .contextMenu {
            ArticleReadMenuButton(article: article, labelStyle: .playedUnplayed)
            Divider()
            ArticleBookmarkMenuButton(article: article)
            ArticleGoToFeedMenuButton(article: article)
            ArticleCopyLinkMenuButton(article: article)
            ArticleShareMenuButton(article: article)
            BookmarkMenuItems(article: article)
        }
    }
}
