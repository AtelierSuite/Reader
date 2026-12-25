import Hanami
import SwiftUI

struct ReaderConversationsSection: View {

    let article: Article
    let feed: Feed?
    @Environment(\.openURL) private var openURL
    @State private var comments: [Comment] = []
    @State private var conversationURL: URL?
    @State private var isLoading = false

    private static let topConversationCount = 3

    var body: some View {
        Group {
            if isLoading || !comments.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Divider()

                    Button {
                        if let conversationURL {
                            openURL(conversationURL)
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Label(
                                String(localized: "Conversations.Title", table: "Articles"),
                                systemImage: "bubble.left.and.bubble.right"
                            )
                            .font(.title3.bold())
                            if conversationURL != nil {
                                Image(systemName: "chevron.right")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .disabled(conversationURL == nil)

                    if isLoading && comments.isEmpty {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    } else {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(Array(comments.enumerated()), id: \.element.id) { index, comment in
                                if index > 0 {
                                    Divider()
                                }
                                commentRow(comment)
                            }
                        }

                        if let conversationURL {
                            Button {
                                openURL(conversationURL)
                            } label: {
                                Label(
                                    String(localized: "Conversations.JoinButton", table: "Articles"),
                                    systemImage: "arrow.up.right"
                                )
                                .font(.subheadline.weight(.medium))
                            }
                            .buttonStyle(.link)
                        }
                    }
                }
                .padding(.top, 12)
            }
        }
        .task(id: "\(article.id)|\(article.url)") {
            await loadConversation()
        }
    }

    @ViewBuilder
    private func commentRow(_ comment: Comment) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                let authorDisplay = comment.author.isEmpty
                    ? String(localized: "Conversations.UnknownAuthor", table: "Articles")
                    : comment.author
                if InlineImageMarkup.containsInlineImages(authorDisplay) {
                    InlineImageText(text: authorDisplay, fontSize: 13, isMarkdownStripped: true)
                        .fontWeight(.semibold)
                } else {
                    Text(authorDisplay)
                        .font(.subheadline.weight(.semibold))
                }
                if let date = comment.createdDate {
                    Text(verbatim: "·")
                        .foregroundStyle(.secondary)
                    Text(date, format: .relative(presentation: .named))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)

            if InlineImageMarkup.containsInlineImages(comment.body) {
                InlineImageText(text: comment.body, fontSize: 13)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text(comment.body)
                    .font(.subheadline)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func loadConversation() async {
        comments = []
        conversationURL = nil
        isLoading = false

        guard let source = FeedProviderRegistry.commentsProvider(for: article, in: feed) else {
            return
        }
        conversationURL = source.commentsURL(for: article, in: feed)
        let database = DatabaseManager.shared
        let articleID = article.id
        let useCache = !article.isEphemeral

        if useCache {
            if let cached = try? database.cachedComments(forArticleID: articleID), !cached.isEmpty {
                comments = cached
                return
            }
            if (try? database.hasFetchedComments(forArticleID: articleID)) == true {
                return
            }
        }

        isLoading = true
        defer { isLoading = false }
        do {
            let fetched = try await source.fetchComments(
                for: article,
                in: feed,
                limit: Self.topConversationCount
            )
            if useCache {
                try? database.replaceComments(fetched, forArticleID: articleID)
                comments = (try? database.cachedComments(forArticleID: articleID)) ?? []
            } else {
                comments = fetched.enumerated().map { index, item in
                    Comment.fromFetched(item, rank: index)
                }
            }
        } catch {
        }
    }
}
