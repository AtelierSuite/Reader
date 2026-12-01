import Foundation

/// Groups timed pieces of recognized speech into segments, breaking at sentence ends,
/// at pauses, and before a segment grows too long to read as one block.
nonisolated struct TranscriptSegmentBuilder {

    static let pauseThreshold: TimeInterval = 0.8
    static let softMaximumDuration: TimeInterval = 12
    static let hardMaximumDuration: TimeInterval = 24

    private(set) var segments: [TranscriptSegment] = []
    private var buffer = ""
    private var segmentStart: TimeInterval?
    private var segmentEnd: TimeInterval = 0

    mutating func consume(_ piece: String, start: TimeInterval?, end: TimeInterval?) {
        if let start, let segmentStart {
            let pausedLongEnough = start - segmentEnd >= Self.pauseThreshold
            let ranTooLong = start - segmentStart >= Self.hardMaximumDuration
            if pausedLongEnough || ranTooLong {
                flush()
            }
        }
        if let start, segmentStart == nil {
            segmentStart = start
            segmentEnd = start
        }
        if let end {
            segmentEnd = max(segmentEnd, end)
        }
        buffer.append(piece)

        guard let segmentStart else { return }
        let duration = segmentEnd - segmentStart
        if Self.endsSentence(piece) || (duration >= Self.softMaximumDuration && Self.endsClause(piece)) {
            flush()
        }
    }

    mutating func flush() {
        let trimmed = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        defer {
            buffer = ""
            segmentStart = nil
        }
        guard !trimmed.isEmpty, let start = segmentStart else { return }
        segments.append(TranscriptSegment(
            id: segments.count,
            start: start,
            end: max(segmentEnd, start + 0.001),
            text: trimmed
        ))
    }

    private static func endsSentence(_ piece: String) -> Bool {
        guard let last = piece.trimmingCharacters(in: .whitespacesAndNewlines).last else { return false }
        return ".!?。？！".contains(last)
    }

    private static func endsClause(_ piece: String) -> Bool {
        guard let last = piece.trimmingCharacters(in: .whitespacesAndNewlines).last else { return false }
        return ",;:、，；：".contains(last)
    }
}
