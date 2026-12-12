import Foundation

public enum NLPProcessingCoordinator {

    /// Processes unprocessed articles if Content Insights is enabled.
    /// `onProgress` is coalesced per chunk to avoid MainActor hitches.
    public static func processNewArticlesIfEnabled(
        onBegin: @escaping @Sendable (Int) async -> Void = { _ in },
        onProgress: @escaping @Sendable (Int) async -> Void = { _ in }
    ) async {
        let defaults = UserDefaults.standard
        let contentInsightsEnabled = defaults.bool(forKey: "Intelligence.ContentInsights.Enabled")
        guard contentInsightsEnabled else {
            log("NLPCoordinator", "processNewArticlesIfEnabled: content insights disabled, skipping")
            return
        }

        if ProcessInfo.processInfo.isLowPowerModeEnabled {
            log("NLPCoordinator", "processNewArticlesIfEnabled: Low Power Mode is on, deferring")
            return
        }

        if DeviceConditions.isThermallyConstrained {
            log("NLPCoordinator", "processNewArticlesIfEnabled: device is hot, deferring")
            return
        }

        let database = DatabaseManager.shared
        let sevenDaysAgo = Date().addingTimeInterval(-7 * 24 * 3600)

        let startTime = Date()
        log("NLPCoordinator", "processNewArticlesIfEnabled: starting")

        await runUnprocessedBatch(
            database: database,
            since: sevenDaysAgo,
            startTime: startTime,
            onBegin: onBegin,
            onProgress: onProgress
        )
    }

    @concurrent
    private nonisolated static func runUnprocessedBatch(
        database: DatabaseManager,
        since sevenDaysAgo: Date,
        startTime: Date,
        onBegin: @escaping @Sendable (Int) async -> Void,
        onProgress: @escaping @Sendable (Int) async -> Void
    ) async {
        await withBackgroundActivity(reason: "nlp-processing") {
            guard !Task.isCancelled else { return }
            let toProcess = (try? database.unprocessedNLPArticles(since: sevenDaysAgo, limit: 200)) ?? []

            log("NLPCoordinator", "processNewArticlesIfEnabled: \(toProcess.count) articles to process")

            await onBegin(toProcess.count)
            guard !Task.isCancelled else { return }

            let requests = toProcess.map {
                NLPArticleProcessor.Request(
                    articleID: $0.id, needsSentiment: $0.needsSentiment, needsEntities: $0.needsEntities
                )
            }
            await NLPArticleProcessor.shared.process(requests, onProgress: onProgress)

            let elapsed = Date().timeIntervalSince(startTime)
            log("NLPCoordinator", "processNewArticlesIfEnabled: finished \(toProcess.count) articles in \(String(format: "%.2f", elapsed))s")
        }
    }

    /// Processes the given article IDs inline as part of a per-feed refresh pipeline.
    /// Skipped when content insights are disabled, in Low Power Mode or while the device is hot.
    @concurrent public nonisolated static func processArticles(ids: [Int64]) async {
        guard !ids.isEmpty else { return }
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: "Intelligence.ContentInsights.Enabled") else { return }
        guard DeviceConditions.allowsAutomaticHeavyWork else { return }
        await NLPArticleProcessor.shared.process(ids.map { NLPArticleProcessor.Request(articleID: $0) })
    }
}
