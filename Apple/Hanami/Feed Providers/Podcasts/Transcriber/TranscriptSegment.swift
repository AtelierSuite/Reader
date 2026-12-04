import Foundation

public nonisolated struct TranscriptSegment: Codable, Identifiable, Sendable, Hashable {
    public let id: Int
    public let start: TimeInterval
    public let end: TimeInterval
    public let text: String
    public var speaker: String?
    /// Where each timed word begins in `text`, in characters, alongside when it is spoken.
    public var wordOffsets: [Int]?
    public var wordStarts: [TimeInterval]?

    /// How much of `text`, in characters, has been spoken by `time`.
    public func spokenLength(at time: TimeInterval) -> Int? {
        guard let wordOffsets, let wordStarts, wordOffsets.count == wordStarts.count else { return nil }
        guard let nextWord = wordStarts.firstIndex(where: { $0 > time }) else { return text.count }
        return wordOffsets[nextWord]
    }
}
