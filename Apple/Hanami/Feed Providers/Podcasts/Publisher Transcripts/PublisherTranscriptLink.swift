import Foundation

/// A transcript the publisher links from an episode with `podcast:transcript`.
public nonisolated struct PublisherTranscriptLink: Sendable, Equatable {

    public enum Format: Sendable {
        case json
        case webVTT
        case subRip
        case untimed

        /// Formats with speakers and finer timings rank higher; untimed ones are not used.
        var preference: Int {
            switch self {
            case .json: 3
            case .webVTT: 2
            case .subRip: 1
            case .untimed: 0
            }
        }
    }

    public let url: String
    public let type: String

    public var format: Format {
        if type.contains("json") { return .json }
        if type.contains("vtt") { return .webVTT }
        if type.contains("srt") || type.contains("subrip") { return .subRip }
        return .untimed
    }
}
