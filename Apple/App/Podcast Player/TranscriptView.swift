import SwiftUI
import Hanami

/// Reads the playback position itself, so the transcript follows along wherever it is shown.
struct TranscriptView: View {

    let segments: [TranscriptSegment]
    let playbackTime: () -> TimeInterval
    let onSeek: (TimeInterval) -> Void
    /// Proxy from the enclosing scroll view; required so auto-follow doesn't nest scroll views.
    let scrollProxy: ScrollViewProxy
    @Binding var isAutoScrolling: Bool

    @State private var lastActiveID: Int?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let activeSegmentID = activeSegmentID(at: playbackTime())
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(segments.indices, id: \.self) { index in
                    let segment = segments[index]
                    if let speaker = segment.speaker, index == 0 || segments[index - 1].speaker != speaker {
                        Text(speaker)
                            .font(.footnote)
                            .fontWeight(.semibold)
                            .foregroundStyle(.secondary)
                            .padding(.top, index == 0 ? 0 : 8)
                    }
                    TranscriptSegmentRow(
                        segment: segment,
                        isActive: segment.id == activeSegmentID,
                        playbackTime: playbackTime,
                        onSeek: onSeek
                    )
                    .id(segment.id)
                }
            }
            .padding(.vertical, 12)
            .onChange(of: activeSegmentID) { _, newID in
                guard isAutoScrolling, let newID else { return }
                if newID != lastActiveID {
                    lastActiveID = newID
                    withAnimation(.smooth) {
                        scrollProxy.scrollTo(newID, anchor: .center)
                    }
                }
            }
        }
    }

    private func activeSegmentID(at time: TimeInterval) -> Int? {
        var low = 0
        var high = segments.count - 1
        var result: Int?
        while low <= high {
            let mid = (low + high) / 2
            if segments[mid].start <= time {
                result = segments[mid].id
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return result
    }
}
