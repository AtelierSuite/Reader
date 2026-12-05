import Foundation
#if canImport(os)
import os
#endif

/// Collects per-feed refresh durations so a refresh of many feeds writes them in one transaction.
nonisolated final class FeedRefreshMetricBuffer: Sendable {

    static let shared = FeedRefreshMetricBuffer()

    private struct State {
        var pendingSamples: [FeedRefreshMetricSample] = []
        var isFlushScheduled = false
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    func record(feedID: Int64, durationMs: Int) {
        let shouldScheduleFlush = state.withLock { state in
            state.pendingSamples.append(FeedRefreshMetricSample(feedID: feedID, durationMs: durationMs))
            guard !state.isFlushScheduled else { return false }
            state.isFlushScheduled = true
            return true
        }
        guard shouldScheduleFlush else { return }
        Task.detached(priority: .utility) {
            try? await Task.sleep(for: .seconds(3))
            await self.flush()
        }
    }

    func flush() async {
        let samples = state.withLock { state in
            let samples = state.pendingSamples
            state.pendingSamples = []
            state.isFlushScheduled = false
            return samples
        }
        guard !samples.isEmpty else { return }
        let database = DatabaseManager.shared
        do {
            try await withBackgroundActivity(reason: "Record refresh metrics") {
                try database.recordFeedRefreshMetrics(samples)
            }
            log("FeedRefresh", "metrics recorded count=\(samples.count)")
        } catch {
            log("FeedRefresh", "metrics record failed count=\(samples.count) error=\(error.localizedDescription)")
        }
    }
}

nonisolated struct FeedRefreshMetricSample: Sendable {
    let feedID: Int64
    let durationMs: Int
}
