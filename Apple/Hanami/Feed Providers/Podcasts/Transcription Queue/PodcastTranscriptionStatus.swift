import Foundation

public nonisolated enum PodcastTranscriptionStatus: Sendable, Equatable {
    case waiting
    case transcribing(progress: Double)
    case failed

    public var isActive: Bool {
        self != .failed
    }

    public var progress: Double {
        if case .transcribing(let progress) = self { return progress }
        return 0
    }
}
