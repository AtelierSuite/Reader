import Foundation
import SwiftSoup

public nonisolated extension HTMLContentExtractor {

    static func promoteAudioEmbeds(_ audios: [Element], baseURL: URL? = nil) {
        for audio in audios where audio.parent() != nil {
            guard let resolved = audioSource(from: audio, baseURL: baseURL) else {
                _ = try? audio.remove()
                continue
            }
            let marker = "{{AUDIO}}\(resolved){{/AUDIO}}"
            let target = outermostAudioWrapper(for: audio)
            do {
                try target.before("<p>\(marker)</p>")
                try target.remove()
            } catch {
            }
        }
    }

    static func promoteVideoEmbeds(_ videos: [Element], baseURL: URL? = nil) {
        for video in videos where video.parent() != nil {
            guard let resolved = mediaSource(from: video, baseURL: baseURL) else {
                _ = try? video.remove()
                continue
            }
            let aspectSuffix = videoAspectSuffix(for: video)
            let marker = "{{VIDEO}}\(resolved)\(aspectSuffix){{/VIDEO}}"
            let target = outermostAudioWrapper(for: video)
            do {
                try target.before("<p>\(marker)</p>")
                try target.remove()
            } catch {
            }
        }
    }

    private static func videoAspectSuffix(for video: Element) -> String {
        guard let width = Double((try? video.attr("width")) ?? ""),
              let height = Double((try? video.attr("height")) ?? ""),
              width > 0, height > 0 else {
            return ""
        }
        return String(format: "|%.4f", width / height)
    }

    private static func audioSource(from audio: Element, baseURL: URL?) -> String? {
        mediaSource(from: audio, baseURL: baseURL)
    }

    private static func mediaSource(from element: Element, baseURL: URL?) -> String? {
        let direct = (try? element.attr("src")) ?? ""
        if !direct.isEmpty, let resolved = resolveURL(direct, against: baseURL) {
            return resolved
        }
        if let sources = try? element.select("source[src]") {
            for source in sources {
                let src = (try? source.attr("src")) ?? ""
                if src.isEmpty { continue }
                if let resolved = resolveURL(src, against: baseURL) {
                    return resolved
                }
            }
        }
        return nil
    }

    private static func outermostAudioWrapper(for element: Element) -> Element {
        let wrapperTags: Set<String> = ["figure", "div", "aside", "p", "span"]
        var current: Element = element
        while let parent = current.parent(),
              wrapperTags.contains(parent.tagName().lowercased()) {
            let siblings = parent.children().filter { $0 !== current }
            let siblingHasText = siblings.contains { sibling in
                let text = ((try? sibling.text()) ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                return !text.isEmpty
            }
            if siblingHasText { break }
            let ownText = parent.ownText()
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !ownText.isEmpty { break }
            current = parent
        }
        return current
    }
}
