import SwiftUI
import Hanami

/// The article viewer's destinations, both the stored article and the
/// ephemeral one opened through `sakura://open`.
struct BrowserArticleDestinations: ViewModifier {

    @Environment(FeedManager.self) private var feedManager
    @Binding var path: NavigationPath

    func body(content: Content) -> some View {
        content
            .navigationDestination(for: Article.self) { article in
                articleDestination(article)
                    .environment(\.browserPathToken, .article(article.id))
            }
            .navigationDestination(for: EphemeralArticleDestination.self) { destination in
                BrowserEphemeralArticleDestination(
                    destination: destination,
                    path: $path
                )
            }
    }

    /// An article that came from a feed names the feed, with the article's own
    /// title beneath it: the bar says where you are, and the page itself is
    /// already headed by the title.
    @ViewBuilder
    private func articleDestination(_ article: Article) -> some View {
        let feed = feedManager.feed(forArticle: article)
        ArticleDestinationView(article: article)
            .browserNavigationEnvironment(path: $path)
            .browserPage(
                title: feed?.title ?? article.displayTitle,
                subtitle: feed == nil
                    ? URL(string: article.url)?.host
                    : article.displayTitle,
                contentTitle: article.displayTitle,
                symbolName: "doc.text",
                feedID: feed?.id,
                siteURL: feed == nil ? article.url : nil
            )
    }
}

private struct BrowserEphemeralArticleDestination: View {

    let destination: EphemeralArticleDestination
    @Binding var path: NavigationPath
    @State private var resolvedTitle: String?

    private var initialTitle: String? {
        let trimmed = destination.article.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != destination.article.url else { return nil }
        return trimmed
    }

    private var host: String? {
        URL(string: destination.article.url)?.host
    }

    private var effectiveTitle: String? {
        resolvedTitle ?? initialTitle
    }

    var body: some View {
        ArticleDestinationView(
            article: destination.article,
            overrideMode: destination.mode,
            overrideTextMode: destination.textMode
        )
        .environment(\.browserPageTitleReporter) { title in
            resolvedTitle = title
        }
        .browserNavigationEnvironment(path: $path)
        .browserPage(
            title: effectiveTitle ?? host ?? destination.article.url,
            subtitle: effectiveTitle != nil ? host : nil,
            contentTitle: effectiveTitle,
            symbolName: "doc.text",
            siteURL: destination.article.url
        )
        .environment(\.browserPathToken, .ephemeralArticle(url: destination.article.url))
        .task(id: destination.article.url) {
            guard destination.mode != .viewer,
                  effectiveTitle == nil,
                  let url = URL(string: destination.article.url) else { return }
            let request = URLRequest.sakura(url: url)
            guard let (data, response) = try? await HTTPSPreferringSession.shared.pageData(for: request),
                  let html = HTMLDataDecoder.decode(data, response: response),
                  !BotChallengeDetector.looksLikeChallenge(html, response: response),
                  let pageTitle = await HTMLContentExtractor.pageTitle(offMainActorFromHTML: html)
            else { return }
            if resolvedTitle == nil {
                resolvedTitle = pageTitle
            }
        }
    }
}

extension View {
    func browserArticleDestinations(path: Binding<NavigationPath>) -> some View {
        modifier(BrowserArticleDestinations(path: path))
    }
}
