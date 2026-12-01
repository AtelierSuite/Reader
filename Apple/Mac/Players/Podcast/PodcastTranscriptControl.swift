import Hanami
import SwiftUI

/// Showing an episode's transcript, creating one for a downloaded episode
/// that has none, or the progress of one being made.
struct PodcastTranscriptControl: View {

    let article: Article
    let hasTranscript: Bool
    @Binding var showingTranscript: Bool
    private let downloadManager = PodcastDownloadManager.shared
    private let transcriptionQueue = PodcastTranscriptionQueue.shared

    private var canCreateTranscript: Bool {
        !hasTranscript && PodcastTranscriber.isAvailable && downloadManager.isDownloaded(articleID: article.id)
    }

    var body: some View {
        if let status = transcriptionQueue.statuses[article.id], status.isActive {
            HStack(spacing: 8) {
                ProgressView(value: status.progress)
                    .frame(width: 100)
                    .help(String(localized: "Transcript.Creating", table: "Podcast"))
                Button(String(localized: "Shared.Cancel")) {
                    transcriptionQueue.cancel(articleID: article.id)
                }
            }
        } else if canCreateTranscript {
            Button(String(localized: "Transcript.Create", table: "Podcast"), systemImage: "quote.bubble") {
                transcriptionQueue.enqueue(articleID: article.id)
            }
        } else {
            Toggle(isOn: $showingTranscript.animation(.smooth.speed(2.0))) {
                Label(String(localized: "Transcripts.Title", table: "Podcast"), systemImage: "quote.bubble")
            }
            .toggleStyle(.button)
            .disabled(!hasTranscript)
        }
    }
}
