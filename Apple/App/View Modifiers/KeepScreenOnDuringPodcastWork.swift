import SwiftUI
import Hanami

/// Keeps the screen awake while podcast downloads or transcriptions are active.
struct KeepScreenOnDuringPodcastWork: ViewModifier {
    @State private var manager = PodcastDownloadManager.shared

    func body(content: Content) -> some View {
        content
            .onChange(of: manager.hasWorkInProgress, initial: true) { _, hasWorkInProgress in
                ScreenWakeCoordinator.shared.setHeld(hasWorkInProgress, for: .podcastWork)
            }
            .onDisappear {
                ScreenWakeCoordinator.shared.release(.podcastWork)
            }
    }
}

extension View {
    func keepScreenOnDuringPodcastWork() -> some View {
        modifier(KeepScreenOnDuringPodcastWork())
    }
}
