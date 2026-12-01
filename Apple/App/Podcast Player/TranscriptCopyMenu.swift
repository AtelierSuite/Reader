import SwiftUI
import Hanami

struct TranscriptCopyMenu: View {

    let segment: TranscriptSegment
    let segments: [TranscriptSegment]

    var body: some View {
        Button(String(localized: "Transcript.Copy", table: "Podcast"), systemImage: "doc.on.doc") {
            copy(segment.text)
        }
        Button(String(localized: "Transcript.CopyAll", table: "Podcast"), systemImage: "doc.on.doc.fill") {
            copy(Self.fullText(of: segments))
        }
        ShareLink(item: segment.text) {
            Label(String(localized: "Article.Share", table: "Articles"), systemImage: "square.and.arrow.up")
        }
    }

    /// One paragraph per speaker turn, or per block when the transcript names no speakers.
    static func fullText(of segments: [TranscriptSegment]) -> String {
        var paragraphs: [String] = []
        var previousSpeaker: String?
        for segment in segments {
            if let speaker = segment.speaker {
                if speaker == previousSpeaker, let last = paragraphs.popLast() {
                    paragraphs.append(last + " " + segment.text)
                } else {
                    paragraphs.append("\(speaker): \(segment.text)")
                }
                previousSpeaker = speaker
            } else {
                paragraphs.append(segment.text)
                previousSpeaker = nil
            }
        }
        return paragraphs.joined(separator: "\n\n")
    }

    private func copy(_ text: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #else
        UIPasteboard.general.string = text
        #endif
    }
}
