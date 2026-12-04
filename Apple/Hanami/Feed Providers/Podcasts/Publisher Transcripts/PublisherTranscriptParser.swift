import Foundation

/// Reads the transcript formats podcasts publish and regroups their cues, which are
/// often single words or caption lines, into the segments the player shows.
nonisolated enum PublisherTranscriptParser {

    static func parse(_ data: Data) -> [TranscriptSegment] {
        guard let decoded = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            return []
        }
        let text = decoded.trimmingCharacters(in: CharacterSet(charactersIn: "\u{FEFF}").union(.whitespacesAndNewlines))
        let cues = text.hasPrefix("{") || text.hasPrefix("[")
            ? jsonCues(from: data)
            : TimedTextCueParser.cues(from: text)
        return segments(from: cues)
    }

    static func segments(from cues: [TranscriptCue]) -> [TranscriptSegment] {
        var builder = TranscriptSegmentBuilder()
        for cue in cues.sorted(by: { $0.start < $1.start }) where !cue.text.isEmpty {
            for sentence in sentences(in: cue) {
                builder.consume(
                    sentence.text,
                    start: sentence.start,
                    end: sentence.end,
                    speaker: sentence.speaker,
                    separatesPieces: true
                )
            }
        }
        builder.flush()
        return builder.segments
    }

    /// A cue holding several sentences is split, timing each by its share of the cue's text.
    private static func sentences(in cue: TranscriptCue) -> [TranscriptCue] {
        var texts: [String] = []
        var current = ""
        var previous: Character?
        for character in cue.text {
            if let previous {
                let endsSpacedSentence = ".!?".contains(previous) && character.isWhitespace
                let endsUnspacedSentence = "。！？".contains(previous) && !"。！？」』）".contains(character)
                if endsSpacedSentence || endsUnspacedSentence {
                    texts.append(current)
                    current = ""
                }
            }
            current.append(character)
            previous = character
        }
        texts.append(current)
        texts = texts.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard texts.count > 1 else { return [cue] }

        let totalLength = Double(texts.reduce(0) { $0 + $1.count })
        let duration = cue.end - cue.start
        var consumedLength = 0.0
        return texts.map { text in
            let start = cue.start + duration * consumedLength / totalLength
            consumedLength += Double(text.count)
            let end = cue.start + duration * consumedLength / totalLength
            return TranscriptCue(start: start, end: end, text: text, speaker: cue.speaker)
        }
    }

    private static func jsonCues(from data: Data) -> [TranscriptCue] {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return [] }
        let entries = (root as? [String: Any])?["segments"] as? [[String: Any]] ?? root as? [[String: Any]] ?? []
        return entries.compactMap { entry in
            guard let start = seconds(entry["startTime"]),
                  let body = (entry["body"] ?? entry["text"]) as? String else { return nil }
            let speaker = (entry["speaker"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return TranscriptCue(
                start: start,
                end: seconds(entry["endTime"]) ?? start,
                text: body.trimmingCharacters(in: .whitespacesAndNewlines),
                speaker: (speaker?.isEmpty ?? true) ? nil : speaker
            )
        }
    }

    private static func seconds(_ value: Any?) -> TimeInterval? {
        if let number = value as? NSNumber { return number.doubleValue }
        if let string = value as? String { return TimeInterval(string) }
        return nil
    }
}
