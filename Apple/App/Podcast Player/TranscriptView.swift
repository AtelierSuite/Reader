import SwiftUI
import Hanami

/// Reads the playback position itself, so the transcript follows along wherever it is shown.
struct TranscriptView: View {

    let segments: [TranscriptSegment]
    let playbackTime: () -> TimeInterval
    let isPlaying: Bool
    let seekRevision: Int
    let onSeek: (TimeInterval) -> Void
    /// Proxy from the enclosing scroll view; required so auto-follow doesn't nest scroll views.
    let scrollProxy: ScrollViewProxy
    @Binding var isAutoScrolling: Bool
    var isSearchActive: Binding<Bool> = .constant(false)

    private static let searchFieldID = "TranscriptSearchField"

    @State private var lastActiveID: Int?
    @State private var searchText = ""
    @State private var isSearchFieldFocused = false

    private var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Searching narrows the transcript to the blocks that mention the term.
    private var visibleIndices: [Int] {
        guard isSearching else { return Array(segments.indices) }
        let term = searchText.trimmingCharacters(in: .whitespaces)
        return segments.indices.filter { segments[$0].text.localizedStandardContains(term) }
    }

    var body: some View {
        TimelineView(.periodic(by: 0.5, isPaused: !isPlaying)) { _ in
            let activeSegmentID = activeSegmentID(at: playbackTime())
            let visibleIndices = visibleIndices
            LazyVStack(alignment: .leading, spacing: 10) {
                TranscriptSearchField(text: $searchText) { focused in
                    isSearchFieldFocused = focused
                    if focused {
                        bringSearchFieldToTop()
                    }
                }
                .padding(.bottom, 6)
                .id(Self.searchFieldID)
                ForEach(visibleIndices, id: \.self) { index in
                    let segment = segments[index]
                    if let speaker = segment.speaker,
                       isSearching || index == 0 || segments[index - 1].speaker != speaker {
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
                        isPlaying: isPlaying,
                        onSeek: { time in
                            searchText = ""
                            onSeek(time)
                        }
                    )
                    .id(segment.id)
                    .contextMenu {
                        TranscriptCopyMenu(segment: segment, segments: segments)
                    }
                }
                if isSearching || isSearchFieldFocused {
                    // Room to keep the field at the top however few blocks match.
                    Color.clear
                        .containerRelativeFrame(.vertical)
                }
            }
            .padding(.vertical, 12)
            .onChange(of: isSearching || isSearchFieldFocused, initial: true) { _, active in
                isSearchActive.wrappedValue = active
            }
            .onChange(of: activeSegmentID) { _, newID in
                guard isAutoScrolling, !isSearching, let newID else { return }
                if newID != lastActiveID {
                    lastActiveID = newID
                    withAnimation(.smooth) {
                        scrollProxy.scrollTo(newID, anchor: .center)
                    }
                }
            }
        }
    }

    /// Waits for the keyboard's own scrolling to settle, which would otherwise win.
    private func bringSearchFieldToTop() {
        isAutoScrolling = false
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            withAnimation(.smooth) {
                scrollProxy.scrollTo(Self.searchFieldID, anchor: UnitPoint(x: 0.5, y: 0.12))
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
