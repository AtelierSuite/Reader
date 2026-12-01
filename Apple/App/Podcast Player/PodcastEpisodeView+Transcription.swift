import SwiftUI
import Hanami

extension PodcastEpisodeView {

    /// Overlay button that re-enables transcript auto-scroll and jumps to the active segment.
    @ViewBuilder
    func followAlongOverlay(scrollProxy: ScrollViewProxy) -> some View {
        if showingTranscript, let transcript, !transcript.isEmpty, !isTranscriptAutoScrolling,
           !isSearchingTranscript {
            Button {
                isTranscriptAutoScrolling = true
                isKeepingScreenAwake = true
                ScreenWakeCoordinator.shared.hold(.transcriptFollowAlong)
                let currentTime = audioPlayer.currentTime()
                if let active = transcript.last(where: { $0.start <= currentTime })?.id {
                    withAnimation(.smooth) {
                        scrollProxy.scrollTo(active, anchor: .center)
                    }
                }
            } label: {
                Text(String(localized: "Transcript.FollowAlong", table: "Podcast"))
                    .font(.body)
                    .fontWeight(.semibold)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
            }
            .compatibleGlassButtonStyle()
            .padding(.bottom, 12)
        }
    }
}
