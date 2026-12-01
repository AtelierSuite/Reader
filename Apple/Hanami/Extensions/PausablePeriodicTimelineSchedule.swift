import SwiftUI

/// A periodic schedule that stops producing updates while paused, so views
/// that follow playback don't keep waking the app when nothing is moving.
public nonisolated struct PausablePeriodicTimelineSchedule: TimelineSchedule {

    let interval: TimeInterval
    let isPaused: Bool

    public func entries(from startDate: Date, mode: TimelineScheduleMode) -> AnySequence<Date> {
        guard !isPaused else { return AnySequence([startDate]) }
        return AnySequence(
            PeriodicTimelineSchedule(from: startDate, by: interval).entries(from: startDate, mode: mode)
        )
    }
}

public extension TimelineSchedule where Self == PausablePeriodicTimelineSchedule {

    nonisolated static func periodic(by interval: TimeInterval, isPaused: Bool) -> PausablePeriodicTimelineSchedule {
        PausablePeriodicTimelineSchedule(interval: interval, isPaused: isPaused)
    }
}
