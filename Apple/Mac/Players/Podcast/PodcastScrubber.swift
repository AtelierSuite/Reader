import Hanami
import SwiftUI

/// The shared player's position on iOS's flat seek bar, read twice a second while playing.
struct PodcastScrubber: View {

    let player: AudioPlayer

    var body: some View {
        TimelineView(.periodic(by: 0.5, isPaused: !player.isPlaying)) { _ in
            let _ = player.seekRevision
            SeekBarView(currentTime: player.currentTime(), duration: player.duration) { time in
                player.seek(to: time)
            }
        }
    }
}
