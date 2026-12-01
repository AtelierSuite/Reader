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
    private var segmentSpeaker: String?
    private var wordOffsets: [Int] = []
    private var wordStarts: [TimeInterval] = []

    /// `separatesPieces` is for sources whose pieces are whole words or lines without their own spacing.
    mutating func consume(
        _ piece: String,
        start: TimeInterval?,
        end: TimeInterval?,
        speaker: String? = nil,
        separatesPieces: Bool = false
    ) {
        if let start, let segmentStart {
            let pausedLongEnough = start - segmentEnd >= Self.pauseThreshold
            let ranTooLong = start - segmentStart >= Self.hardMaximumDuration
            if pausedLongEnough || ranTooLong || speaker != segmentSpeaker {
                flush()
            }
        }
        if separatesPieces, let last = buffer.last, let first = piece.first,
           Self.needsSpace(between: last, and: first) {
            buffer.append(" ")
        }
        segmentSpeaker = speaker
        if let start, segmentStart == nil {
            segmentStart = start
            segmentEnd = start
        }
        if let end {
            segmentEnd = max(segmentEnd, end)
        }
        if let start {
            let leadingWhitespace = piece.prefix { $0.isWhitespace }.count
            wordOffsets.append(buffer.count + leadingWhitespace)
            wordStarts.append(start)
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
            wordOffsets = []
            wordStarts = []
        }
        guard !trimmed.isEmpty, let start = segmentStart else { return }
        let trimmedPrefixLength = buffer.prefix { $0.isWhitespace || $0.isNewline }.count
        let hasWordTimings = wordOffsets.count > 1
        segments.append(TranscriptSegment(
            id: segments.count,
            start: start,
            end: max(segmentEnd, start + 0.001),
            text: trimmed,
            speaker: segmentSpeaker,
            wordOffsets: hasWordTimings ? wordOffsets.map { max(0, $0 - trimmedPrefixLength) } : nil,
            wordStarts: hasWordTimings ? wordStarts.map { ($0 * 100).rounded() / 100 } : nil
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

    private static func needsSpace(between last: Character, and first: Character) -> Bool {
        if last.isWhitespace || first.isWhitespace { return false }
        if ".,!?;:%)]}'’".contains(first) { return false }
        return !(isUnspacedScript(last) && isUnspacedScript(first))
    }

    /// Chinese and Japanese text, and their punctuation, run together without spaces.
    private static func isUnspacedScript(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first?.value else { return false }
        return (0x3000...0x30FF).contains(scalar)
            || (0x3400...0x9FFF).contains(scalar)
            || (0xFF00...0xFFEF).contains(scalar)
    }
}
