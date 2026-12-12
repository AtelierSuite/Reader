import SwiftUI
import Hanami

struct GridArticleCell: View {

    @Environment(FeedManager.self) private var feedManager
    let article: Article
    @AppStorage(DisplayStyleOptions.storageKey(for: .grid)) private var styleOptions = DisplayStyleOptions()

    private var tileAspectRatio: CGFloat {
        CGFloat(styleOptions.resolvedImageAspectRatio(default: .square).widthToHeightRatio ?? 1.0)
    }

    var body: some View {
        let isRead = feedManager.isRead(article)
        let readIndicator = styleOptions.resolvedGridReadIndicator
        Group {
            if let imageURL = article.imageURL, let url = URL(string: imageURL) {
                CachedAsyncImage(url: url, maxPixelSize: 600) {
                    Rectangle()
                        .fill(.secondary.opacity(0.15))
                }
            }
        }
        .aspectRatio(tileAspectRatio, contentMode: .fit)
        .blur(radius: article.hasSpoiler ? 16 : 0)
        .clipped()
        .opacity(readIndicator == .dim && isRead ? 0.55 : 1.0)
        .contentShape(.rect)
        .overlay(alignment: .topLeading) {
            if readIndicator == .badge && !isRead {
                Circle()
                    .fill(Color.platformAccent)
                    .frame(width: 8, height: 8)
                    .shadow(radius: 1)
                    .padding(6)
            }
        }
        .overlay(alignment: .bottomLeading) {
            if styleOptions.overlayText ?? false {
                LinearGradient(
                    colors: [.black.opacity(0.7), .clear],
                    startPoint: .bottom,
                    endPoint: .top
                )
                .frame(height: 52)
                .overlay(alignment: .bottomLeading) {
                    Text(article.displayTitle)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .padding(6)
                }
            }
        }
        .overlay(alignment: .topTrailing) {
            if feedManager.carouselImageURLs(for: article).count > 1 {
                Image(systemName: "square.on.square.fill")
                    .font(.caption)
                    .foregroundStyle(.white)
                    .shadow(radius: 2)
                    .padding(6)
            } else if article.url.contains("/reel/") {
                Image(systemName: "play.fill")
                    .font(.caption)
                    .foregroundStyle(.white)
                    .shadow(radius: 2)
                    .padding(6)
            }
        }
    }
}
