import SwiftUI
import Hanami

struct PhotosArticleCardMedia: View {

    @Environment(FeedManager.self) private var feedManager
    let article: Article
    let maxPixelSize: CGFloat
    @Binding var photoImage: UIImage?
    @Binding var imageAspectRatio: CGFloat?
    var aspectCap: ImageAspectRatioOption = .portrait
    var onDoubleTap: (() -> Void)?
    @State private var currentPage: Int = 0

    private static let minimumAspectRatio: CGFloat = 4.0 / 5.0

    private var carouselImageURLs: [String] {
        feedManager.carouselImageURLs(for: article)
    }

    private static let minimumPageAspectRatio: CGFloat = 1.0 / 2.0

    // Manga and illustration pages are tall, and cropping them to 4:5 cuts panels off.
    private var minimumAspectRatio: CGFloat {
        switch aspectCap {
        case .square:
            return 1.0
        case .original:
            return 0.25
        default:
            let showsWholePages = feedManager.feed(forArticle: article).map { PixivProvider.isFeedURL($0.url) } ?? false
            return showsWholePages ? Self.minimumPageAspectRatio : Self.minimumAspectRatio
        }
    }

    private var effectiveAspectRatio: CGFloat {
        if aspectCap == .square {
            return 1.0
        }
        return max(imageAspectRatio ?? Self.minimumAspectRatio, minimumAspectRatio)
    }

    var body: some View {
        if carouselImageURLs.count > 1 {
            carouselView
        } else if article.imageURL != nil, photoImage != nil || imageAspectRatio != nil {
            singleImageView(photoImage)
        }
    }

    @ViewBuilder
    private var carouselView: some View {
        let urls = carouselImageURLs.compactMap { URL(string: $0) }
        if !urls.isEmpty {
            TabView(selection: $currentPage) {
                ForEach(Array(urls.enumerated()), id: \.offset) { index, url in
                    CachedAsyncImage(url: url, maxPixelSize: maxPixelSize) {
                        Rectangle()
                            .fill(.secondary.opacity(0.1))
                    }
                    .allowsHitTesting(false)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .aspectRatio(effectiveAspectRatio, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .blur(radius: article.hasSpoiler ? 20 : 0)
            .clipped()
            .overlay(alignment: .bottom) {
                PageDotsView(count: urls.count, current: currentPage)
                    .padding(.bottom, 8)
            }
            .task(id: currentPage) {
                guard urls.indices.contains(currentPage) else { return }
                photoImage = nil
                let loaded = await CachedAsyncImage<EmptyView>.loadImage(
                    from: urls[currentPage], maxPixelSize: maxPixelSize
                )
                guard !Task.isCancelled else { return }
                if photoImage !== loaded {
                    photoImage = loaded
                }
                if currentPage == 0, let loaded, loaded.size.height > 0 {
                    let ratio = loaded.size.width / loaded.size.height
                    if imageAspectRatio != ratio {
                        imageAspectRatio = ratio
                    }
                }
            }
            .padding(.bottom, 10)
        }
    }

    private func singleImageView(_ image: UIImage?) -> some View {
        ArticleLink(article: article, label: {
            Color.clear
                .aspectRatio(effectiveAspectRatio, contentMode: .fit)
                .overlay {
                    if let image {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .debugLayout()
                    } else {
                        Rectangle()
                            .fill(.secondary.opacity(0.1))
                    }
                }
                .frame(maxWidth: .infinity)
                .blur(radius: article.hasSpoiler ? 20 : 0)
                .clipped()
                .overlay {
                    if article.url.contains("/reel/") {
                        Image(systemName: "play.fill")
                            .font(.title)
                            .foregroundStyle(.white)
                            .padding(16)
                            .background(.black.opacity(0.45), in: .circle)
                    }
                }
        })
        .buttonStyle(.plain)
        .simultaneousGesture(
            TapGesture(count: 2).onEnded {
                onDoubleTap?()
            }
        )
        .padding(.bottom, 10)
        .transition(.opacity)
    }
}
