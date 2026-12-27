import Foundation

public extension BlueskyProvider {

    func fetchAuthorFeed(handle: String, pageCount: Int = 1) async -> BlueskyFeedFetchResult {
        (try? await loadAuthorFeed(handle: handle, pageCount: pageCount))
            ?? BlueskyFeedFetchResult(posts: [], displayName: nil, profileImageURL: nil)
    }

    internal func loadAuthorFeed(handle: String, pageCount: Int) async throws -> BlueskyFeedFetchResult {
        guard let did = await Self.resolveDID(forHandle: handle) ?? handle.asDIDIfValid else {
            throw URLError(.cannotFindHost)
        }
        let posts = try await Self.loadAuthorFeedPosts(actor: did, pageCount: pageCount)
        if let firstAuthor = posts.first {
            return BlueskyFeedFetchResult(
                posts: posts,
                displayName: firstAuthor.author.isEmpty ? nil : firstAuthor.author,
                profileImageURL: nil
            )
        }
        let profile = await Self.fetchActorProfile(actor: did)
        return BlueskyFeedFetchResult(
            posts: [],
            displayName: profile?.displayName,
            profileImageURL: profile?.profileImageURL
        )
    }

    nonisolated static func fetchAuthorFeedPosts(actor: String, pageCount: Int = 1) async -> [ParsedBlueskyPost] {
        (try? await loadAuthorFeedPosts(actor: actor, pageCount: pageCount)) ?? []
    }

    private nonisolated static func loadAuthorFeedPosts(
        actor: String, pageCount: Int
    ) async throws -> [ParsedBlueskyPost] {
        do {
            return try await fetchPostPages(
                "app.bsky.feed.getAuthorFeed",
                query: [
                    URLQueryItem(name: "actor", value: actor),
                    URLQueryItem(name: "filter", value: "posts_no_replies")
                ],
                pageCount: pageCount
            )
        } catch {
            log("BlueskyFeed", "getAuthorFeed failed - \(error.localizedDescription)")
            throw error
        }
    }
}
