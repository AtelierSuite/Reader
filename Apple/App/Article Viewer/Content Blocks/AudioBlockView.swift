import SwiftUI
import AVFoundation
import Combine
import Hanami

/// Inline audio player for `{{AUDIO}}` markers with a compact control row
/// matching the YouTube embed style.
struct AudioBlockView: View {

    let url: URL

    @State private var playback = InlineAudioPlayback()

    var body: some View {
        controls
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(.thinMaterial)
            .clipShape(.rect(cornerRadius: 12))
            .articleMediaWidthCap()
            .onAppear { playback.prepare(url) }
    }

    @ViewBuilder
    private var controls: some View {
        HStack(spacing: 12) {
            Button(action: playback.togglePlayPause) {
                Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                    .font(.callout)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)

            Button {
                playback.seek(by: -10)
            } label: {
                Image(systemName: "gobackward.10")
                    .font(.callout)
            }
            .buttonStyle(.plain)

            Button {
                playback.seek(by: 10)
            } label: {
                Image(systemName: "goforward.10")
                    .font(.callout)
            }
            .buttonStyle(.plain)

            if playback.isPlaying {
                TimelineView(.periodic(from: .now, by: 1.0)) { _ in
                    timeLabelText
                }
            } else {
                timeLabelText
            }

            Spacer(minLength: 0)
        }
        .foregroundStyle(.primary)
    }

    private var timeLabelText: some View {
        Text(timeLabel)
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }

    private var timeLabel: String {
        let current = Int(max(0, playback.pausedDisplayTime ?? playback.currentTime()))
        let total = Int(max(0, playback.duration))
        return "\(formatTime(current)) / \(formatTime(total))"
    }

    private func formatTime(_ seconds: Int) -> String {
        let minutes = seconds / 60
        let remaining = seconds % 60
        return String(format: "%d:%02d", minutes, remaining)
    }

}

@MainActor @Observable
private final class InlineAudioPlayback {
    var player: AVPlayer?
    var isPlaying = false
    var pausedDisplayTime: TimeInterval?
    var duration: TimeInterval = 0
    var statusObserver: AnyCancellable?
    var endObserver: AnyCancellable?

    func currentTime() -> TimeInterval {
        guard let player else { return 0 }
        let seconds = player.currentTime().seconds
        return seconds.isFinite ? seconds : 0
    }

    isolated deinit {
        player?.pause()
        if isPlaying { releaseAudioSession() }
    }

    func prepare(_ url: URL) {
        guard player == nil else { return }
        let player = AVPlayer(url: url)
        self.player = player

        statusObserver = player.publisher(for: \.currentItem?.duration)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] newDuration in
                if let newDuration, newDuration.isNumeric {
                    self?.duration = newDuration.seconds
                }
            }

        endObserver = NotificationCenter.default
            .publisher(for: AVPlayerItem.didPlayToEndTimeNotification, object: player.currentItem)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.isPlaying = false
                self.pausedDisplayTime = 0
                self.player?.seek(to: .zero)
                self.releaseAudioSession()
            }
    }

    /// Left alone while the podcast or video player is using the session.
    private func releaseAudioSession() {
        guard !AudioPlayer.shared.isPlaying, !YouTubePlayerSession.shared.isActive else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func togglePlayPause() {
        guard let player else { return }
        if isPlaying {
            player.pause()
            pausedDisplayTime = currentTime()
            releaseAudioSession()
        } else {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try? AVAudioSession.sharedInstance().setActive(true)
            player.play()
            pausedDisplayTime = nil
        }
        isPlaying.toggle()
    }

    func seek(by delta: TimeInterval) {
        guard let player else { return }
        let target = max(0, min(duration, currentTime() + delta))
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
        if !isPlaying {
            pausedDisplayTime = target
        }
    }
}
