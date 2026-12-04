import Hanami
import SwiftUI

/// What the reader shows for a podcast episode: the shared player's controls
/// above the episode's notes, or its transcript once one has been made.
struct PodcastPlayerView: View {

    let article: Article
    let feed: Feed?
    let feedManager: FeedManager
    private let player = AudioPlayer.shared
    private let downloadManager = PodcastDownloadManager.shared
    private let transcriptionQueue = PodcastTranscriptionQueue.shared
    @State private var transcript: [TranscriptSegment]?
    @State private var showingTranscript = false
    @State private var isTranscriptAutoScrolling = true

    private var isCurrentEpisode: Bool {
        player.currentArticleID == article.id
    }

    var body: some View {
        ScrollViewReader { scrollProxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    if showingTranscript, let transcript, !transcript.isEmpty {
                        TranscriptView(
                            segments: transcript,
                            playbackTime: { isCurrentEpisode ? player.currentTime() : 0 },
                            isPlaying: isCurrentEpisode && player.isPlaying,
                            seekRevision: player.seekRevision,
                            onSeek: seek,
                            scrollProxy: scrollProxy,
                            isAutoScrolling: $isTranscriptAutoScrolling
                        )
                    } else {
                        PodcastEpisodeNotes(article: article)
                    }
                }
                .padding(32)
                .frame(maxWidth: 820)
                .frame(maxWidth: .infinity)
            }
        }
        .task(id: article.id) { await refreshTranscript() }
        .onChange(of: downloadManager.activeDownloads[article.id]?.state) { _, state in
            if state == .completed || state == nil {
                Task { await refreshTranscript() }
            }
        }
        .onChange(of: transcriptionQueue.statuses[article.id]) { _, status in
            if status == nil {
                loadTranscript()
            }
        }
    }

    /// The artwork beside the episode's details and controls, as a Mac
    /// player lays out, rather than stacked as on a phone.
    private var header: some View {
        HStack(alignment: .center, spacing: 28) {
            TodayThumbnail(urlString: article.imageURL ?? feed?.iconURL)
                .frame(width: 200, height: 200)
                .clipShape(.rect(cornerRadius: 16))
                .shadow(radius: 12, y: 6)
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(article.displayTitle)
                        .font(.title2)
                        .fontWeight(.bold)
                        .lineLimit(3)
                        .textSelection(.enabled)
                    if let feed {
                        Text(feed.title)
                            .foregroundStyle(.secondary)
                    }
                }
                if isCurrentEpisode {
                    PodcastScrubber(player: player)
                }
                PodcastPlaybackControls(player: player, isCurrentEpisode: isCurrentEpisode) {
                    PodcastPlayback.start(article, feedManager: feedManager)
                }
                HStack(spacing: 8) {
                    PodcastDownloadControl(article: article)
                    PodcastTranscriptControl(
                        article: article,
                        hasTranscript: !(transcript?.isEmpty ?? true),
                        showingTranscript: $showingTranscript
                    )
                }
                .buttonStyle(.bordered)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Shows the stored transcript, fetching the publisher's when the episode has none.
    private func refreshTranscript() async {
        let articleID = article.id
        loadTranscript()
        guard transcript == nil else { return }
        if await PublisherTranscriptLoader.shared.loadIfNeeded(articleID: articleID), articleID == article.id {
            loadTranscript()
        }
    }

    private func loadTranscript() {
        let cached = try? DatabaseManager.shared.cachedTranscript(for: article.id)
        transcript = (cached?.isEmpty ?? true) ? nil : cached
        if transcript == nil {
            showingTranscript = false
        }
    }

    /// Starts the episode first when the transcript is read before it plays.
    private func seek(to time: TimeInterval) {
        if !isCurrentEpisode {
            PodcastPlayback.start(article, feedManager: feedManager)
        }
        player.seek(to: time)
    }
}
