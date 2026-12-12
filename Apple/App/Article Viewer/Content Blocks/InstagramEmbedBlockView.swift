import SwiftUI
import Hanami

struct InstagramEmbedBlockView: View {

    let url: URL
    var onTap: ((URL) -> Void)?

    @State private var post: ParsedInstagramPost?
    @State private var isLoading = false
    @State private var loadFailed = false
    @State private var hasSession = InstagramProvider.hasSession()
    @State private var isShowingLogin = false
    @State private var imageAspectRatio: CGFloat?
    @State private var imageSize: CGSize?

    private var shortcode: String? {
        InstagramProvider.extractPostShortcode(from: url)
    }

    var body: some View {
        content
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                Color(uiColor: .secondarySystemBackground),
                in: RoundedRectangle(cornerRadius: 12)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(.primary.opacity(0.2), lineWidth: 0.5)
            }
            .contentShape(.rect(cornerRadius: 12))
            .onTapGesture {
                if hasSession {
                    openPost()
                } else {
                    isShowingLogin = true
                }
            }
            .sheet(isPresented: $isShowingLogin, onDismiss: {
                refreshSessionAndLoad()
            }, content: {
                InstagramLoginView()
            })
            .onReceive(
                NotificationCenter.default.publisher(
                    for: ProviderSessionEvents.sessionEstablishedNotification
                )
            ) { notification in
                if let service = notification.object as? ProviderSessionEvents.Service,
                   service == .instagram {
                    refreshSessionAndLoad()
                }
            }
            .task { await loadPost() }
            .articleMediaWidthCap()
    }

    @ViewBuilder
    private var content: some View {
        VStack(alignment: .leading, spacing: 8) {
            header

            if let post {
                mediaView(for: post)

                if !post.text.isEmpty {
                    Text(post.text)
                        .font(.callout)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                        .textSelection(.enabled)
                }
            } else if !hasSession {
                Button {
                    isShowingLogin = true
                } label: {
                    Label(
                        String(localized: "Article.Embed.InstagramSignInToView", table: "Articles"),
                        systemImage: "person.crop.circle"
                    )
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.tint)
                }
                .buttonStyle(.plain)
            } else if isLoading {
                HStack(spacing: 8) {
                    ProgressView()
                    Text(String(localized: "Article.Embed.InstagramLoading", table: "Articles"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text(String(localized: "Article.Embed.InstagramOpenPost", table: "Articles"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Button {
                openPost()
            } label: {
                HStack(spacing: 4) {
                    Text(url.absoluteString)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up.forward.square")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var header: some View {
        HStack(spacing: 6) {
            if let post {
                Text(post.author)
                    .font(.subheadline.bold())
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text("@\(post.authorHandle)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                Text(String(localized: "Article.Embed.InstagramPost", table: "Articles"))
                    .font(.subheadline.bold())
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if let date = post?.publishedDate {
                RelativeTimeText(date: date)
                    .font(.subheadline)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    @ViewBuilder
    private func mediaView(for post: ParsedInstagramPost) -> some View {
        let carouselURLs = post.carouselImageURLs.compactMap(URL.init(string:))
        if carouselURLs.count > 1 {
            TabView {
                ForEach(carouselURLs, id: \.absoluteString) { mediaURL in
                    CachedAsyncImage(url: mediaURL, placeholder: {
                        Rectangle()
                            .fill(.secondary.opacity(0.1))
                    })
                    .scaledToFill()
                    .clipped()
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .automatic))
            .aspectRatio(1, contentMode: .fit)
            .clipShape(.rect(cornerRadius: 8))
        } else if let imageURLString = post.imageURL, let mediaURL = URL(string: imageURLString) {
            CachedAsyncImage(url: mediaURL, onImageLoaded: { image in
                imageAspectRatio = image.size.width / image.size.height
                imageSize = image.size
            }, placeholder: {
                Rectangle()
                    .fill(.secondary.opacity(0.1))
            })
            .aspectRatio(imageAspectRatio ?? 1, contentMode: .fit)
            .frame(maxWidth: imageSize?.width)
            .clipShape(.rect(cornerRadius: 8))
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    private func openPost() {
        if let onTap {
            onTap(url)
        } else {
            UIApplication.shared.open(url)
        }
    }

    private func refreshSessionAndLoad() {
        hasSession = InstagramProvider.hasSession()
        guard hasSession else { return }
        loadFailed = false
        Task { await loadPost() }
    }

    private func loadPost() async {
        guard post == nil, !loadFailed, !isLoading,
              let shortcode else {
            return
        }
        hasSession = InstagramProvider.hasSession()
        guard hasSession else { return }
        isLoading = true
        defer { isLoading = false }
        let provider = InstagramProvider()
        if let parsed = await provider.fetchSinglePost(shortcode: shortcode) {
            post = parsed
        } else {
            loadFailed = true
        }
    }
}
