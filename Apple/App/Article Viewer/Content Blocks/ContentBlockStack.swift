import SwiftUI
import Hanami

/// Renders a sequence of `ContentBlock`s
struct ContentBlockStack: View {

    enum TextStyle {
        case primary
        case white
    }

    let text: String
    var textStyle: TextStyle = .primary
    var font: UIFont = .preferredFont(forTextStyle: .body)
    let imageNamespace: Namespace.ID
    let onImageTap: (URL) -> Void
    var onLinkTap: ((URL) -> Void)?

    var body: some View {
        let blocks = ContentBlock.cachedIdentifiedBlocks(text)
        ForEach(blocks) { identified in
            switch identified.block {
            case .text(let content):
                textView(content)
            case .code(let content):
                CodeBlockView(code: content)
            case .image(let url, let link):
                ImageBlockView(
                    url: url,
                    link: link,
                    namespace: imageNamespace
                ) {
                    onImageTap(url)
                }
            case .video(let url, let aspectRatio, let isGIF):
                if isGIF {
                    GIFVideoBlockView(url: url, aspectRatio: aspectRatio ?? 16 / 9)
                } else {
                    VideoBlockView(url: url, aspectRatio: aspectRatio ?? 16 / 9)
                }
            case .audio(let url):
                AudioBlockView(url: url)
            case .youtube(let videoID):
                YouTubeEmbedBlockView(videoID: videoID)
            case .xPost(let url):
                XEmbedBlockView(url: url, onTap: onLinkTap)
            case .embed(.instagram, let url):
                InstagramEmbedBlockView(url: url, onTap: onLinkTap)
            case .embed(let provider, let url):
                EmbedBlockView(provider: provider, url: url, onTap: onLinkTap)
            case .table(let header, let rows):
                TableBlockView(
                    header: header,
                    rows: rows,
                    textStyle: textStyle,
                    imageNamespace: imageNamespace,
                    onImageTap: onImageTap,
                    onLinkTap: onLinkTap
                )
            case .definitionList(let items):
                DefinitionListBlockView(
                    items: items,
                    textStyle: textStyle,
                    imageNamespace: imageNamespace,
                    onImageTap: onImageTap,
                    onLinkTap: onLinkTap
                )
            case .math(let latex):
                MathBlockView(latex: latex)
            case .spoiler(let label, let content):
                SpoilerBlockView(
                    label: label,
                    content: content,
                    textStyle: textStyle,
                    font: font,
                    imageNamespace: imageNamespace,
                    onImageTap: onImageTap,
                    onLinkTap: onLinkTap
                )
            }
        }
    }

    @ViewBuilder
    private func textView(_ content: String) -> some View {
        if InlineImageMarkup.containsInlineImages(content) {
            InlineImageText(text: content, lineHeight: font.lineHeight)
                .font(Font(font))
                .foregroundStyle(textStyle == .white ? .white : .primary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            switch textStyle {
            case .primary:
                SelectableText(content, font: font, onLinkTap: onLinkTap)
            case .white:
                SelectableText(content, font: font, textColor: .white, onLinkTap: onLinkTap)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
