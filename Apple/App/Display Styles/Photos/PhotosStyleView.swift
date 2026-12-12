import SwiftUI
import Hanami

struct PhotosStyleView: View {

    @Environment(FeedManager.self) var feedManager
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    let articles: [Article]
    var onLoadMore: (() -> Void)?
    var headerView: AnyView?

    private var usesTwoColumns: Bool {
        horizontalSizeClass == .regular
    }

    var body: some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: 0) {
                if let headerView {
                    headerView
                }
                if usesTwoColumns {
                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(), spacing: 16, alignment: .top),
                            GridItem(.flexible(), spacing: 16, alignment: .top)
                        ],
                        spacing: 16
                    ) {
                        ForEach(articles) { article in
                            PhotosArticleCard(article: article)
                                .markReadOnScroll(article: article)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, headerView == nil ? 12 : 0)
                } else {
                    ForEach(articles) { article in
                        PhotosArticleCard(article: article)
                            .markReadOnScroll(article: article)
                    }
                }
                if let onLoadMore {
                    LoadMoreFooter(action: onLoadMore)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 20)
                }
            }
        }
        .trackScrollActivity()
        .loadsMoreNearEnd(onLoadMore)
    }
}
