import Hanami
import SwiftUI

struct PortraitPosterHeaderView<Subtitle: View>: View {

    let article: Article
    let displayTitle: String
    let posterURL: URL
    let namespace: Namespace.ID
    let onTapPoster: (URL) -> Void
    @ViewBuilder let subtitle: () -> Subtitle

    private var posterWidth: CGFloat {
        UIDevice.current.userInterfaceIdiom == .pad ? 132 : 108
    }

    private var posterHeight: CGFloat {
        round(posterWidth * 1.5)
    }

    private var resolvedTitle: String {
        article.filmMetadata?.filmTitle ?? displayTitle
    }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Button {
                onTapPoster(posterURL)
            } label: {
                CachedAsyncImage(url: posterURL, maxPixelSize: posterHeight * 3) {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(.secondary.opacity(0.15))
                }
                .frame(width: posterWidth, height: posterHeight)
                .clipShape(.rect(cornerRadius: 10))
                .overlay {
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(.primary.opacity(0.2), lineWidth: 0.5)
                }
                .matchedTransitionSource(id: posterURL, in: namespace)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 8) {
                Text(resolvedTitle)
                    .font(.title2.bold())
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)

                if let metadata = article.filmMetadata {
                    if let filmYear = metadata.filmYear {
                        Text(filmYear)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    if let badges = metadata.formattedBadges {
                        Text(badges)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                    }

                    if let watchedDate = metadata.formattedWatchedDate {
                        Text(String(localized: "Letterboxd.WatchedOn \(watchedDate)", table: "Articles"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                subtitle()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
