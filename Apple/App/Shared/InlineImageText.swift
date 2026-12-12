import SwiftUI
import Hanami

struct InlineImageText: View {

    let text: String
    var lineHeight: CGFloat = UIFont.preferredFont(forTextStyle: .body).lineHeight
    var isMarkdownStripped = false

    @State private var loadedImages: [URL: UIImage] = [:]

    nonisolated(unsafe) private static let imageCache: NSCache<NSURL, UIImage> = {
        let cache = NSCache<NSURL, UIImage>()
        cache.countLimit = 300
        return cache
    }()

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
                    return partial + Text(Image(uiImage: scaled))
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
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        if let attributed = try? AttributedString(markdown: value, options: options) {
            return Text(attributed)
        }
        return Text(value)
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
               let image = UIImage(data: data) {
                Self.imageCache.setObject(image, forKey: url as NSURL)
                loadedImages[url] = image
            }
        }
    }

    private static func scaledImage(_ image: UIImage, toHeight targetHeight: CGFloat) -> UIImage {
        guard image.size.height > 0, targetHeight > 0 else { return image }
        let aspectRatio = image.size.width / image.size.height
        let targetWidth = max(targetHeight * aspectRatio, 1)
        let targetSize = CGSize(width: targetWidth, height: targetHeight)
        let renderer = UIGraphicsImageRenderer(size: targetSize)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }
}
