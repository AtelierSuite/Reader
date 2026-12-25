import Foundation
import SwiftSoup

nonisolated extension HTMLContentExtractor {

    struct CollectedEmbedCandidates {
        var iframes: [Element] = []
        var liteYouTubes: [Element] = []
        var youtubeShells: [Element] = []
        var twitterBlockquotes: [Element] = []
        var tiktokBlockquotes: [Element] = []
        var instagramBlockquotes: [Element] = []
        var blueskyEmbeds: [Element] = []
        var gistScripts: [Element] = []
        var singleChildAnchors: [Element] = []
        var audios: [Element] = []
        var videos: [Element] = []
    }

    static func collectEmbedCandidates(in document: Document) -> CollectedEmbedCandidates {
        var candidates = CollectedEmbedCandidates()
        if let body = document.body() {
            scanEmbedCandidates(in: body, into: &candidates)
        } else {
            scanEmbedCandidates(in: document, into: &candidates)
        }
        return candidates
    }

    private static func scanEmbedCandidates(
        in container: Element,
        depth: Int = 0,
        into candidates: inout CollectedEmbedCandidates
    ) {
        guard depth < maxTraversalDepth else { return }
        let containerTag = container.tagName().lowercased()
        let children = container.children().array()
        let isSingleChildAnchorContainer = (containerTag == "p" || containerTag == "figure")
            && children.count == 1

        for child in children {
            let tagName = child.tagName().lowercased()
            switch tagName {
            case "iframe":
                candidates.iframes.append(child)
            case "lite-youtube":
                if child.hasAttr("videoid") {
                    candidates.liteYouTubes.append(child)
                }
            case "div":
                if child.hasAttr("data-youtube-id") || child.hasAttr("data-youtube-video-id") {
                    candidates.youtubeShells.append(child)
                }
                if child.hasClass("bluesky-embed") {
                    candidates.blueskyEmbeds.append(child)
                }
            case "blockquote":
                if child.hasClass("twitter-tweet") {
                    candidates.twitterBlockquotes.append(child)
                } else if child.hasClass("tiktok-embed") {
                    candidates.tiktokBlockquotes.append(child)
                } else if child.hasClass("instagram-media") {
                    candidates.instagramBlockquotes.append(child)
                } else if child.hasClass("bluesky-embed") {
                    candidates.blueskyEmbeds.append(child)
                }
            case "script":
                if let source = try? child.attr("src"), source.contains("gist.github.com") {
                    candidates.gistScripts.append(child)
                }
            case "a":
                if isSingleChildAnchorContainer, child.hasAttr("href") {
                    candidates.singleChildAnchors.append(child)
                }
            case "audio":
                candidates.audios.append(child)
            case "video":
                candidates.videos.append(child)
            default:
                break
            }
            scanEmbedCandidates(in: child, depth: depth + 1, into: &candidates)
        }
    }
}
