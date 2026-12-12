import SwiftUI
import Hanami

struct PodcastStyleView: View {

    @Environment(FeedManager.self) var feedManager
    @Environment(\.iPadArticleSelection) private var iPadArticleSelection
    let articles: [Article]
    var onLoadMore: (() -> Void)?
    var headerView: AnyView?
    @AppStorage(DisplayStyleOptions.storageKey(for: .podcast)) private var styleOptions = DisplayStyleOptions()

    private var swapsSwipeActions: Bool {
        styleOptions.swapSwipeActions ?? false
    }

    var body: some View {
        List {
            if let headerView {
                headerView
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets())
            }
            ForEach(articles) { article in
                ZStack {
                    Button {
                        handleRowTap(for: article)
                    } label: {
                        EmptyView()
                    }
                    .opacity(0)

                    PodcastEpisodeRow(article: article)
                        .markReadOnScroll(article: article)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                .listRowSeparator(.hidden, edges: .top)
                .listRowSeparator(.visible, edges: .bottom)
                .swipeActions(edge: .leading) {
                    if swapsSwipeActions {
                        ArticleBookmarkSwipeButton(article: article)
                    } else {
                        ArticleReadSwipeButton(
                            article: article, readSymbol: "arrow.uturn.backward", unreadSymbol: "checkmark"
                        )
                    }
                }
                .swipeActions(edge: .trailing) {
                    if swapsSwipeActions {
                        ArticleReadSwipeButton(
                            article: article, readSymbol: "arrow.uturn.backward", unreadSymbol: "checkmark"
                        )
                    } else {
                        ArticleBookmarkSwipeButton(article: article)
                    }
                }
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

    private func handleRowTap(for article: Article) {
        if styleOptions.resolvedPodcastTapAction == .play, article.isPodcastEpisode {
            let audioPlayer = AudioPlayer.shared
            if audioPlayer.currentArticleID == article.id {
                audioPlayer.togglePlayPause()
                return
            }
            let playbackURL: URL?
            if let localURL = PodcastDownloadManager.shared.localFileURL(for: article.id) {
                playbackURL = localURL
            } else if let audioURLString = article.audioURL {
                playbackURL = URL(string: audioURLString)
            } else {
                playbackURL = nil
            }
            if let playbackURL {
                feedManager.markRead(article)
                let feed = feedManager.feed(forArticle: article)
                audioPlayer.play(
                    url: playbackURL,
                    articleID: article.id,
                    feedID: article.feedID,
                    episodeTitle: article.displayTitle,
                    feedTitle: feed?.title ?? "",
                    artworkURL: article.imageURL,
                    feedIconURL: feed?.iconURL,
                    episodeDuration: article.duration
                )
                return
            }
        }
        feedManager.markRead(article)
        if let iPadArticleSelection {
            iPadArticleSelection.wrappedValue = article
        } else {
            MediaPresenter.shared.presentPodcast(article)
        }
    }
}
