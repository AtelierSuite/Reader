import AppKit
import SwiftUI

struct RemoteImage: View {

    let url: URL
    @State private var naturalWidth: CGFloat?

    var body: some View {
        CachedImage(url: url, onImageLoaded: { image in
            let width = image.size.width
            if width > 0, naturalWidth != width {
                naturalWidth = width
            }
        }) { phase in
            switch phase {
            case .success(let image):
                image
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: naturalWidth ?? .infinity)
                    .clipShape(.rect(cornerRadius: 8))
            case .failure:
                EmptyView()
            default:
                RoundedRectangle(cornerRadius: 8)
                    .fill(.quinary)
                    .frame(height: 180)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
