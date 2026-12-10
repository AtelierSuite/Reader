import SwiftUI
import Hanami

struct YouTubeUpcomingOverlay: View {

    let broadcast: YouTubeUpcomingBroadcast
    let thumbnailURL: URL?

    var body: some View {
        Color.black
            .overlay {
                AsyncImage(url: thumbnailURL) { image in
                    image.resizable().aspectRatio(contentMode: .fill)
                } placeholder: {
                    Color.black
                }
                .opacity(0.55)
            }
            .overlay {
                LinearGradient(
                    colors: [.black.opacity(0.85), .black.opacity(0)],
                    startPoint: .bottom,
                    endPoint: .top
                )
            }
            .overlay(alignment: .bottomLeading) {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    details(at: context.date)
                }
                .padding(16)
            }
            .clipped()
            .allowsHitTesting(false)
    }

    private func details(at now: Date) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: broadcast.isPremiere ? "play.square.stack" : "dot.radiowaves.left.and.right")
                .font(.title2)
                .padding(.bottom, 4)
            Text(headline(at: now))
                .font(.headline)
            if let start = broadcast.scheduledStart, start > now {
                Text(start, style: .relative)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.75))
                    .monospacedDigit()
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func headline(at now: Date) -> String {
        guard let start = broadcast.scheduledStart, start > now else {
            return broadcast.isPremiere
                ? String(localized: "YouTube.Upcoming.Premiere.Soon", table: "Integrations")
                : String(localized: "YouTube.Upcoming.Live.Soon", table: "Integrations")
        }
        let formattedStart = start.formatted(date: .abbreviated, time: .shortened)
        return broadcast.isPremiere
            ? String(localized: "YouTube.Upcoming.Premiere.At \(formattedStart)", table: "Integrations")
            : String(localized: "YouTube.Upcoming.Live.At \(formattedStart)", table: "Integrations")
    }

    static func thumbnailURL(for article: Article) -> URL? {
        if let imageURL = article.imageURL, let url = URL(string: imageURL) { return url }
        guard let videoID = SponsorBlockClient.extractVideoID(from: article.url) else { return nil }
        return URL(string: "https://i.ytimg.com/vi/\(videoID)/hqdefault.jpg")
    }
}
