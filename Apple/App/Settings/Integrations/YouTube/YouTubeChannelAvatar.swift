import SwiftUI

struct YouTubeChannelAvatar: View {

    let url: URL?

    var body: some View {
        AsyncImage(url: url) { image in
            image
                .resizable()
                .scaledToFill()
        } placeholder: {
            Image(systemName: "person.crop.circle.fill")
                .resizable()
                .foregroundStyle(.tertiary)
        }
        .frame(width: 32, height: 32)
        .clipShape(.circle)
    }
}
