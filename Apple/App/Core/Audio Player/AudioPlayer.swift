import AVFoundation
import Combine
import MediaPlayer
import SwiftUI
import Hanami

@Observable
final class AudioPlayer {

    static let shared = AudioPlayer(isPrimary: true)

    /// Whether this is the app-wide shared player. Detached-window instances
    /// are not primary and skip mutual-exclusion with `YouTubePlayerSession.shared`.
    @ObservationIgnored
    let isPrimary: Bool

    // MARK: - State

    var isPlaying = false
    var duration: TimeInterval = 0
    var isLoading = false
    /// Bumped on every seek, so views paused with the player still follow the position.
    var seekRevision = 0

    var currentArticleID: Int64?
    var currentFeedID: Int64?
    var currentEpisodeTitle: String?
    var currentFeedTitle: String?
    var currentArtworkURL: String?
    var artworkGeneration = UUID()
    var cachedArtwork: MPMediaItemArtwork?

    var playbackRate: Float = 1.0

    // MARK: - Internal

    var player: AVPlayer?
    var cancellables: Set<AnyCancellable> = []

    /// Live read of playback position. Views drive their refresh cadence via
    /// `TimelineView` so updates only happen while the seek bar is visible.
    func currentTime() -> TimeInterval {
        guard let player else { return 0 }
        let seconds = player.currentTime().seconds
        return seconds.isFinite ? seconds : 0
    }

    init(isPrimary: Bool = false) {
        self.isPrimary = isPrimary
        let storedRate = UserDefaults.standard.float(forKey: "Podcast.PlaybackSpeed")
        playbackRate = storedRate > 0 ? storedRate : 1.0
        if isPrimary {
            configureRemoteCommands()
        }
    }

    // MARK: - Audio Session

    /// macOS has no audio session to configure; playback just starts.
    private func activateAudioSession() {
        #if !os(macOS)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio)
        try? session.setActive(true)
        #endif
    }

    private func deactivateAudioSession() {
        #if !os(macOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }

    // MARK: - Playback

    func play(
        url: URL,
        articleID: Int64,
        feedID: Int64,
        episodeTitle: String,
        feedTitle: String,
        artworkURL: String?,
        feedIconURL: String? = nil,
        episodeDuration: Int?
    ) {
        resetPlayback()
        if isPrimary {
            Task { @MainActor in
                YouTubePlayerSession.shared.clear()
            }
        }

        activateAudioSession()
        isLoading = true
        currentArticleID = articleID
        currentFeedID = feedID
        currentEpisodeTitle = episodeTitle
        currentFeedTitle = feedTitle
        currentArtworkURL = artworkURL
        loadArtwork(from: artworkURL ?? feedIconURL)

        let playerItem = AVPlayerItem(url: url)
        let activePlayer = AVPlayer(playerItem: playerItem)
        player = activePlayer
        observePlaybackStatus(of: activePlayer)

        playerItem.publisher(for: \.status)
            .filter { $0 == .readyToPlay || $0 == .failed }
            .first()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self else { return }
                self.isLoading = false
                guard status == .readyToPlay else {
                    self.isPlaying = false
                    return
                }
                let itemDuration = playerItem.duration.seconds
                self.duration = itemDuration.isFinite ? itemDuration : Double(episodeDuration ?? 0)
                self.player?.play()
                self.player?.rate = self.playbackRate
                self.isPlaying = true
                self.postNowPlayingUpdate()
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification, object: playerItem)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.handlePlaybackEnded()
            }
            .store(in: &cancellables)
    }

    private func observePlaybackStatus(of activePlayer: AVPlayer) {
        activePlayer.publisher(for: \.timeControlStatus)
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak activePlayer] _ in
                guard let self, let activePlayer, self.player === activePlayer, !self.isLoading else { return }
                let playing = activePlayer.timeControlStatus != .paused
                guard self.isPlaying != playing else { return }
                self.isPlaying = playing
                self.postNowPlayingUpdate()
            }
            .store(in: &cancellables)
    }

    private func handlePlaybackEnded() {
        isPlaying = false
        seekRevision += 1
        postNowPlayingUpdate()
        if isPrimary {
            deactivateAudioSession()
        }
    }

    /// Resuming after the episode ended starts it over, with the session active again.
    func prepareToResume() {
        activateAudioSession()
        if duration > 0, currentTime() >= duration - 0.5 {
            seek(to: 0)
        }
    }

    func togglePlayPause() {
        guard player != nil else { return }
        if isPlaying {
            player?.pause()
        } else {
            prepareToResume()
            player?.play()
            player?.rate = playbackRate
        }
        isPlaying.toggle()
        postNowPlayingUpdate()
    }

    func setPlaybackRate(_ rate: Float) {
        playbackRate = rate
        UserDefaults.standard.set(rate, forKey: "Podcast.PlaybackSpeed")
        if isPlaying {
            player?.rate = rate
        }
        postNowPlayingUpdate()
    }

    func seek(to time: TimeInterval) {
        guard time.isFinite else { return }
        let clampedTime = max(time, 0)
        let targetTime = CMTime(seconds: clampedTime, preferredTimescale: 600)
        guard targetTime.isValid, targetTime.isNumeric else { return }
        player?.seek(to: targetTime)
        seekRevision += 1
        updateNowPlayingElapsedTime(clampedTime)
    }

    func skipForward(_ seconds: TimeInterval = 30) {
        seek(to: min(currentTime() + seconds, duration))
    }

    func skipBackward(_ seconds: TimeInterval = 15) {
        seek(to: max(currentTime() - seconds, 0))
    }

    func stop() {
        resetPlayback()
        if isPrimary {
            deactivateAudioSession()
        }
    }

    private func resetPlayback() {
        player?.pause()
        player = nil
        isPlaying = false
        duration = 0
        isLoading = false
        currentArticleID = nil
        currentFeedID = nil
        currentEpisodeTitle = nil
        currentFeedTitle = nil
        currentArtworkURL = nil
        artworkGeneration = UUID()
        cachedArtwork = nil
        cancellables.removeAll()
        clearNowPlayingInfo()
    }
}
