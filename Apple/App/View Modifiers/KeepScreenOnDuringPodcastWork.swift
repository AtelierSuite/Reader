import SwiftUI
import Hanami

/// Keeps the screen awake while podcast downloads or transcriptions are active.
struct KeepScreenOnDuringPodcastWork: ViewModifier {
    @State private var manager = PodcastDownloadManager.shared
    @State private var transcriptionQueue = PodcastTranscriptionQueue.shared

    private var isWorking: Bool {
        !manager.activeDownloads.isEmpty || transcriptionQueue.isTranscribing
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: isWorking, initial: true) { _, isWorking in
                UIApplication.shared.isIdleTimerDisabled = isWorking
            }
            .onDisappear {
                UIApplication.shared.isIdleTimerDisabled = false
            }
    }
}

extension View {
    func keepScreenOnDuringPodcastWork() -> some View {
        modifier(KeepScreenOnDuringPodcastWork())
    }
}
