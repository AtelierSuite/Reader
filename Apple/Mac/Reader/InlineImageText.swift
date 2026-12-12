import AppKit
import Hanami
import SwiftUI

struct InlineImageText: View {

    let text: String
    var fontSize: CGFloat = 15
    var isMarkdownStripped = false

    @State private var loadedImages: [URL: NSImage] = [:]

    nonisolated(unsafe) private static let imageCache: NSCache<NSURL, NSImage> = {
        let cache = NSCache<NSURL, NSImage>()
        cache.countLimit = 300
        return cache
    }()

    private var lineHeight: CGFloat {
        fontSize * 1.2
    }

    private var segments: [InlineImageMarkup.Segment] {
        InlineImageMarkup.segments(from: text)
    }

    private var imageURLs: [URL] {
        segments.compactMap { segment in
            if case .image(let url, _) = segment { return url }
            return nil
        }
    }

    var body: some View {
        composedText
            .font(.system(size: fontSize))
            .task(id: text) {
                await loadMissingImages()
            }
    }

    private var composedText: Text {
        segments.reduce(Text("")) { partial, segment in
            switch segment {
            case .text(let value):
                return partial + textRun(for: value)
            case .image(let url, let alt):
                if let image = loadedImages[url] ?? Self.imageCache.object(forKey: url as NSURL) {
                    let scaled = Self.scaledImage(image, toHeight: lineHeight)
                    return partial + Text(Image(nsImage: scaled))
                        .baselineOffset(-lineHeight * 0.12)
                }
                return partial + Text(alt ?? "")
            }
        }
    }

    private func textRun(for value: String) -> Text {
        if isMarkdownStripped {
            return Text(ContentBlock.stripMarkdown(value))
        }
        return Text(ContentBlockTextCache.attributedText(for: value))
    }

    private func loadMissingImages() async {
        let uniqueURLs = Array(Set(imageURLs))
        for url in uniqueURLs {
            if let cached = Self.imageCache.object(forKey: url as NSURL) {
                loadedImages[url] = cached
                continue
            }
            guard !Task.isCancelled else { return }
            if let (data, _) = try? await URLSession.shared.data(from: url),
               let image = NSImage(data: data) {
                Self.imageCache.setObject(image, forKey: url as NSURL)
                loadedImages[url] = image
            }
        }
    }

    private static func scaledImage(_ image: NSImage, toHeight targetHeight: CGFloat) -> NSImage {
        guard image.size.height > 0, targetHeight > 0 else { return image }
        let aspectRatio = image.size.width / image.size.height
        let targetSize = NSSize(width: max(targetHeight * aspectRatio, 1), height: targetHeight)
        let resized = NSImage(size: targetSize)
        resized.lockFocus()
        image.draw(
            in: NSRect(origin: .zero, size: targetSize),
            from: NSRect(origin: .zero, size: image.size),
            operation: .sourceOver,
            fraction: 1.0
        )
        resized.unlockFocus()
        return resized
    }
}
