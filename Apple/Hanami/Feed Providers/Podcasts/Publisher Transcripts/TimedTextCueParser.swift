import Foundation

/// WebVTT and SubRip share their cue layout: a timing line followed by the lines spoken.
nonisolated enum TimedTextCueParser {

    static func cues(from text: String) -> [TranscriptCue] {
        var cues: [TranscriptCue] = []
        var current: TranscriptCue?
        var currentLines: [String] = []

        func finishCue() {
            guard var cue = current else { return }
            let (spokenText, speaker) = spokenContent(of: currentLines)
            cue.text = spokenText
            cue.speaker = speaker
            cues.append(cue)
            current = nil
            currentLines = []
        }

        for line in text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: .newlines) {
            let trimmedLine = line.trimmingCharacters(in: .whitespaces)
            if let timing = timing(from: trimmedLine) {
                finishCue()
                current = TranscriptCue(start: timing.start, end: timing.end, text: "")
            } else if trimmedLine.isEmpty {
                finishCue()
            } else if current != nil {
                currentLines.append(trimmedLine)
            }
        }
        finishCue()
        return cues
    }

    private static func timing(from line: String) -> (start: TimeInterval, end: TimeInterval)? {
        guard let arrow = line.range(of: "-->") else { return nil }
        let endField = line[arrow.upperBound...].trimmingCharacters(in: .whitespaces)
            .split(separator: " ").first.map(String.init) ?? ""
        guard let start = seconds(from: line[..<arrow.lowerBound].trimmingCharacters(in: .whitespaces)),
              let end = seconds(from: endField) else { return nil }
        return (start, end)
    }

    /// Accepts `hh:mm:ss.mmm`, `mm:ss.mmm` and SubRip's comma before the milliseconds.
    private static func seconds(from timestamp: String) -> TimeInterval? {
        let fields = timestamp.replacingOccurrences(of: ",", with: ".").split(separator: ":")
        guard (2...3).contains(fields.count) else { return nil }
        var total: TimeInterval = 0
        for field in fields {
            guard let value = TimeInterval(field) else { return nil }
            total = total * 60 + value
        }
        return total
    }

    private static func spokenContent(of lines: [String]) -> (text: String, speaker: String?) {
        var speaker: String?
        let joined = lines.joined(separator: " ")
        if let voiceTag = joined.firstMatch(of: #/<v(?:\.[^\s>]+)?\s+([^>]+)>/#) {
            speaker = String(voiceTag.1).trimmingCharacters(in: .whitespaces)
        }
        let withoutTags = joined.replacing(#/<[^>]*>/#, with: "")
        let decoded = withoutTags
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
        return (decoded.trimmingCharacters(in: .whitespaces), speaker)
    }
}
