import Hanami
import SwiftUI

struct ReaderHeader: View {

    let title: String
    let feed: Feed?
    let author: String?
    let publishedDate: Date?
    var score: Int? = nil
    var commentCount: Int? = nil
    var posterURL: URL? = nil
    var filmMetadata: LetterboxdFilmMetadata? = nil

    private var resolvedTitle: String {
        filmMetadata?.filmTitle ?? title
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let posterURL {
                HStack(alignment: .top, spacing: 18) {
                    CachedImage(url: posterURL) { phase in
                        switch phase {
                        case .success(let image):
                            image
                                .resizable()
                                .scaledToFill()
                        default:
                            RoundedRectangle(cornerRadius: 8)
                                .fill(.quinary)
                        }
                    }
                    .frame(width: 116, height: 174)
                    .clipShape(.rect(cornerRadius: 8))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(.primary.opacity(0.15), lineWidth: 0.5)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        headerTitleText(size: 24)
                        if let filmMetadata {
                            filmMetadataBlock(filmMetadata)
                        }
                        metadataRow
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                headerTitleText(size: 26)
                metadataRow
            }
            Divider()
        }
    }

    @ViewBuilder
    private func headerTitleText(size: CGFloat) -> some View {
        if InlineImageMarkup.containsInlineImages(resolvedTitle) {
            InlineImageText(text: resolvedTitle, fontSize: size, isMarkdownStripped: true)
                .fontWeight(.bold)
        } else {
            Text(resolvedTitle)
                .font(.system(size: size, weight: .bold))
                .textSelection(.enabled)
        }
    }

    @ViewBuilder
    private func filmMetadataBlock(_ metadata: LetterboxdFilmMetadata) -> some View {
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

    private var metadataRow: some View {
        HStack(spacing: 6) {
            if let feed {
                Text(feed.title)
            }
            if let author, !author.isEmpty,
               author.caseInsensitiveCompare(feed?.title ?? "") != .orderedSame {
                Text(verbatim: "·")
                if InlineImageMarkup.containsInlineImages(author) {
                    InlineImageText(text: author, fontSize: 13, isMarkdownStripped: true)
                } else {
                    Text(author)
                }
            }
            if let publishedDate {
                Text(verbatim: "·")
                Text(publishedDate, format: .dateTime.day().month().year().hour().minute())
            }
            if score != nil || commentCount != nil {
                Text(verbatim: "·")
                HStack(spacing: 8) {
                    if let score {
                        HStack(spacing: 3) {
                            Image(systemName: "arrow.up")
                            Text(score, format: .number)
                        }
                        .accessibilityLabel(String(localized: "Engagement.Points \(score)", table: "Articles"))
                    }
                    if let commentCount {
                        HStack(spacing: 3) {
                            Image(systemName: "bubble.right")
                            Text(commentCount, format: .number)
                        }
                        .accessibilityLabel(String(localized: "Engagement.Comments \(commentCount)", table: "Articles"))
                    }
                }
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
    }
}
