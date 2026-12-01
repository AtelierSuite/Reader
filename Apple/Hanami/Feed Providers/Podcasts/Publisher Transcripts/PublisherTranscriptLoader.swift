import Foundation

/// Fetches the transcripts publishers link from their episodes.
public actor PublisherTranscriptLoader {

    public static let shared = PublisherTranscriptLoader()

    private var loads: [Int64: Task<Bool, Never>] = [:]

    /// Fetches the publisher's transcript for an episode that has none yet.
    /// Returns whether the episode has a transcript afterwards.
    @discardableResult
    public func loadIfNeeded(articleID: Int64) async -> Bool {
        if let load = loads[articleID] {
            return await load.value
        }
        let load = Task { await Self.load(articleID: articleID) }
        loads[articleID] = load
        let hasTranscript = await load.value
        loads[articleID] = nil
        return hasTranscript
    }

    private nonisolated static func load(articleID: Int64) async -> Bool {
        let database = DatabaseManager.shared
        if database.hasCachedTranscript(for: articleID) { return true }
        guard let link = try? database.publisherTranscriptLink(for: articleID),
              let url = URL(string: link.url) else {
            return false
        }
        do {
            let request = URLRequest.sakura(url: url, timeoutInterval: 30)
            let (data, response) = try await HTTPSPreferringSession.shared.data(for: request)
            if let status = (response as? HTTPURLResponse)?.statusCode, status >= 400 {
                log("PodcastTranscription", "Publisher transcript unavailable for article \(articleID): status \(status)")
                return false
            }
            let segments = PublisherTranscriptParser.parse(data)
            guard !segments.isEmpty else { return false }
            if !database.hasCachedTranscript(for: articleID) {
                try database.cacheTranscript(segments, for: articleID)
            }
            log("PodcastTranscription", "Loaded publisher transcript for article \(articleID)")
            return true
        } catch {
            log("PodcastTranscription", "Publisher transcript failed for article \(articleID): \(error)")
            return false
        }
    }
}
