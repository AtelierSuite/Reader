import SwiftUI
import Hanami

struct FeedImageCarouselView: View {

    let urls: [URL]
    var height: CGFloat = 300

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 8) {
                ForEach(Array(urls.enumerated()), id: \.offset) { _, url in
                    CarouselImageView(url: url, height: height)
                }
            }
            .frame(height: height)
        }
        .scrollClipDisabled()
        .contentMargins(.horizontal, 0)
    }
}
