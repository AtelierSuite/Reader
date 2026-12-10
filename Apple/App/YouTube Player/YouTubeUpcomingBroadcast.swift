import Foundation

nonisolated struct YouTubeUpcomingBroadcast: Equatable, Sendable {
    let scheduledStart: Date?
    let isPremiere: Bool
}
