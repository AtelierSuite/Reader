import SwiftUI

struct TranscriptFollowAlongScreenWake: ViewModifier {
    @Binding var isKeepingScreenAwake: Bool
    let showingTranscript: Bool

    func body(content: Content) -> some View {
        content
            .onChange(of: showingTranscript) { _, isShowing in
                if !isShowing {
                    releaseScreenWake()
                }
            }
            .onDisappear(perform: releaseScreenWake)
    }

    private func releaseScreenWake() {
        guard isKeepingScreenAwake else { return }
        isKeepingScreenAwake = false
        ScreenWakeCoordinator.shared.release(.transcriptFollowAlong)
    }
}

extension View {
    func transcriptFollowAlongScreenWake(
        isKeepingScreenAwake: Binding<Bool>,
        showingTranscript: Bool
    ) -> some View {
        modifier(TranscriptFollowAlongScreenWake(
            isKeepingScreenAwake: isKeepingScreenAwake,
            showingTranscript: showingTranscript
        ))
    }
}
