import SwiftUI
import WebKit
import Hanami

extension YouTubePlayerView {

    static func mergedSegments(_ segments: [SponsorSegment]) -> [SponsorSegment] {
        let sorted = segments.sorted { $0.startTime < $1.startTime }
        var merged: [SponsorSegment] = []
        for segment in sorted {
            guard let previous = merged.last,
                  segment.startTime <= previous.endTime + 0.5 else {
                merged.append(segment)
                continue
            }
            merged[merged.count - 1] = SponsorSegment(
                UUID: previous.UUID,
                category: previous.category,
                startTime: previous.startTime,
                endTime: max(previous.endTime, segment.endTime)
            )
        }
        return merged
    }

    /// The page reports time more often around these, so skips land on time.
    func publishSponsorSegmentStarts() {
        guard sponsorBlockEnabled, !sponsorSegments.isEmpty else { return }
        let starts = sponsorSegments.map { String($0.startTime) }.joined(separator: ",")
        webView?.evaluateJavaScript("window.__ytPreciseTimeStarts = [\(starts)];", completionHandler: nil)
    }

    func checkSponsorSegments(at time: TimeInterval) {
        let previousTime = playbackTimeTracker.lastCheckedTime
        playbackTimeTracker.lastCheckedTime = time
        guard sponsorBlockEnabled, !isAd, !sponsorSegments.isEmpty else { return }
        for segment in sponsorSegments where !skippedSegmentIDs.contains(segment.id) {
            let isInsideSegment = time >= segment.startTime && time < segment.endTime
            // Time events are coalesced, so a short segment can be entered and
            // left between two of them without ever being reported as current.
            let passedStartSinceLastCheck = previousTime < segment.startTime
                && time >= segment.startTime
            guard isInsideSegment || passedStartSinceLastCheck else { continue }
            let resumeTime = segment.endTime + 0.1
            guard resumeTime > time else { continue }
            skippedSegmentIDs.insert(segment.id)
            seek(to: resumeTime)
            playbackTimeTracker.lastCheckedTime = resumeTime
            showSkippedMessage(for: segment)
            return
        }
    }

    private func showSkippedMessage(for segment: SponsorSegment) {
        let categoryName = SponsorBlockCategory(rawValue: segment.category)?
            .displayName ?? segment.category
        skippedSegmentMessage = String(
            localized: "YouTube.SponsorBlock.Skipped \(categoryName)", table: "Integrations"
        )
        skippedSegmentMessageTask?.cancel()
        skippedSegmentMessageTask = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            withAnimation {
                skippedSegmentMessage = nil
            }
        }
    }
}
