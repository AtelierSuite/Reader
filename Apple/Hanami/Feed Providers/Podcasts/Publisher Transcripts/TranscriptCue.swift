import Foundation

nonisolated struct TranscriptCue: Sendable, Equatable {
    var start: TimeInterval
    var end: TimeInterval
    var text: String
    var speaker: String?
}
