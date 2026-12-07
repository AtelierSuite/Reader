import Foundation

extension PodcastTranscriptionQueue {

    func startWorkerIfNeeded() {
        guard worker == nil, !waitingArticleIDs.isEmpty, canStartWork() else { return }
        worker = Task { [weak self] in
            while let self, let articleID = self.takeNextArticleID() {
                let task = Task { await self.transcribe(articleID: articleID) }
                self.currentTask = task
                await task.value
                self.currentTask = nil
                self.currentArticleID = nil
            }
            self?.worker = nil
        }
    }

    private func takeNextArticleID() -> Int64? {
        guard !waitingArticleIDs.isEmpty,
              canStartWork(),
              DeviceConditions.allowsAutomaticHeavyWork else { return nil }
        let articleID = waitingArticleIDs.removeFirst()
        currentArticleID = articleID
        return articleID
    }

    private func transcribe(articleID: Int64) async {
        guard PodcastTranscriber.isAvailable,
              let fileURL = PodcastDownloadManager.shared.localFileURL(for: articleID),
              let article = try? DatabaseManager.shared.article(byID: articleID) else {
            finish(articleID: articleID, status: nil)
            return
        }
        setStatus(.transcribing(progress: 0), for: articleID)
        log("PodcastTranscription", "Transcribing article \(articleID)")

        // Suspension would stall the work mid-file; stopping keeps it queued for the next launch.
        let interruption = InterruptionFlag()
        let assertion = BackgroundActivityAssertion.shared.acquire(reason: "Podcast transcription") { [weak self] in
            interruption.raise()
            Task { @MainActor in self?.currentTask?.cancel() }
        }
        defer { BackgroundActivityAssertion.shared.relinquish(assertion) }

        let reporter = TranscriptionProgressReporter { [weak self] fraction in
            Task { @MainActor in self?.reportProgress(fraction, for: articleID) }
        }
        do {
            let segments = try await PodcastTranscriber.transcribe(
                audioFileURL: fileURL,
                languageSample: [article.title, article.summary ?? ""].joined(separator: "\n"),
                progress: { reporter.report($0) }
            )
            try Task.checkCancellation()
            try DatabaseManager.shared.cacheTranscript(segments, for: articleID)
            log("PodcastTranscription", "Transcribed article \(articleID) into \(segments.count) segment(s)")
            finish(articleID: articleID, status: nil)
        } catch where Task.isCancelled || error is CancellationError {
            log("PodcastTranscription", "Transcription stopped for article \(articleID)")
            if interruption.isRaised {
                setStatus(nil, for: articleID)
            } else {
                finish(articleID: articleID, status: nil)
            }
        } catch {
            log("PodcastTranscription", "Transcription failed for article \(articleID): \(error)")
            finish(articleID: articleID, status: .failed)
        }
    }

    private func finish(articleID: Int64, status: PodcastTranscriptionStatus?) {
        try? DatabaseManager.shared.unqueueTranscription(for: articleID)
        setStatus(status, for: articleID)
    }

    private func reportProgress(_ fraction: Double, for articleID: Int64) {
        guard currentArticleID == articleID, statuses[articleID] != nil else { return }
        setStatus(.transcribing(progress: fraction), for: articleID)
    }
}

private nonisolated final class InterruptionFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var raised = false

    var isRaised: Bool {
        lock.withLock { raised }
    }

    func raise() {
        lock.withLock { raised = true }
    }
}

/// Recognition reports far more often than the interface needs to redraw.
private nonisolated final class TranscriptionProgressReporter: @unchecked Sendable {
    private let lock = NSLock()
    private var lastReported = -1.0
    private let handler: @Sendable (Double) -> Void

    init(handler: @escaping @Sendable (Double) -> Void) {
        self.handler = handler
    }

    func report(_ fraction: Double) {
        let shouldReport = lock.withLock {
            guard fraction - lastReported >= 0.01 else { return false }
            lastReported = fraction
            return true
        }
        if shouldReport {
            handler(fraction)
        }
    }
}
