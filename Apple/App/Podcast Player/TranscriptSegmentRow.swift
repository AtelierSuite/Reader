import SwiftUI
import Hanami

/// One block of the transcript. While it is being spoken, the words already heard stand out.
struct TranscriptSegmentRow: View {

    static let dimmedOpacity = 0.4
    static let upcomingOpacity = 0.6

    let segment: TranscriptSegment
    let isActive: Bool
    let playbackTime: () -> TimeInterval
    let isPlaying: Bool
    let onSeek: (TimeInterval) -> Void

    var body: some View {
        Group {
            if isActive, segment.wordStarts != nil {
                TimelineView(.periodic(by: 0.1, isPaused: !isPlaying)) { _ in
                    Text(spokenText(at: playbackTime()))
                }
            } else {
                Text(segment.text)
                    .foregroundStyle(Color.primary.opacity(isActive ? 1 : Self.dimmedOpacity))
            }
        }
        .font(.body)
        .fontWeight(.semibold)
        .lineSpacing(4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .onTapGesture {
            onSeek(segment.start)
        }
        .animation(.smooth, value: isActive)
    }

    private func spokenText(at time: TimeInterval) -> AttributedString {
        var text = AttributedString(segment.text)
        text.foregroundColor = Color.primary.opacity(Self.upcomingOpacity)
        let spokenLength = segment.spokenLength(at: time) ?? segment.text.count
        let spokenEnd = text.index(text.startIndex, offsetByCharacters: min(spokenLength, segment.text.count))
        text[text.startIndex..<spokenEnd].foregroundColor = Color.primary
        return text
    }
}
