import Foundation
import Observation

/// Transcribes downloaded episodes one at a time. Waiting episodes are recorded
/// in the database, so work cut short by the app closing picks up again later.
@Observable
@MainActor
public final class PodcastTranscriptionQueue {

    public static let shared = PodcastTranscriptionQueue()

    public private(set) var statuses: [Int64: PodcastTranscriptionStatus] = [:]

    var waitingArticleIDs: [Int64] = []
    var currentArticleID: Int64?
    @ObservationIgnored var currentTask: Task<Void, Never>?
    @ObservationIgnored var worker: Task<Void, Never>?

    /// Transcription only runs while this allows it; waiting episodes stay queued otherwise.
    @ObservationIgnored public var canStartWork: @MainActor () -> Bool = { true }

    private init() {}

    public var isTranscribing: Bool {
        currentArticleID != nil || !waitingArticleIDs.isEmpty
    }

    public func enqueue(articleID: Int64) {
        guard PodcastTranscriber.isAvailable else { return }
        guard currentArticleID != articleID, !waitingArticleIDs.contains(articleID) else { return }
        try? DatabaseManager.shared.queueTranscription(for: articleID)
        waitingArticleIDs.append(articleID)
        statuses[articleID] = .waiting
        startWorkerIfNeeded()
    }

    /// Picks up episodes that were still waiting when the app last stopped.
    public func resumeQueuedWork() {
        guard PodcastTranscriber.isAvailable else { return }
        let queued = (try? DatabaseManager.shared.queuedTranscriptionArticleIDs()) ?? []
        for articleID in queued where currentArticleID != articleID && !waitingArticleIDs.contains(articleID) {
            waitingArticleIDs.append(articleID)
            statuses[articleID] = .waiting
        }
        startWorkerIfNeeded()
    }

    public func cancel(articleID: Int64) {
        try? DatabaseManager.shared.unqueueTranscription(for: articleID)
        waitingArticleIDs.removeAll { $0 == articleID }
        statuses[articleID] = nil
        if currentArticleID == articleID {
            currentTask?.cancel()
        }
    }

    public func cancelAll() {
        try? DatabaseManager.shared.unqueueAllTranscriptions()
        waitingArticleIDs.removeAll()
        statuses.removeAll()
        currentTask?.cancel()
    }

    func setStatus(_ status: PodcastTranscriptionStatus?, for articleID: Int64) {
        statuses[articleID] = status
    }
}
