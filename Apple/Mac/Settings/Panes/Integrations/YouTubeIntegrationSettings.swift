import Hanami
import SwiftUI

struct YouTubeIntegrationSettings: View {

    @Environment(FeedManager.self) private var feedManager
    @State private var isSignedIn = false
    @State private var isShowingSubscriptions = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            AccountSessionRow(
                signInTitle: IntegrationText.string("YouTubePlayer.SignIn"),
                signOutTitle: IntegrationText.string("YouTubePlayer.SignOut"),
                checkSession: { await YouTubeWebSession.hasSession() },
                cachedAccount: { YouTubeWebSession.cachedSignedInAccount },
                fetchAccount: { await YouTubeWebSession.fetchSignedInAccount() },
                signOut: { await YouTubeWebSession.clearSession() },
                onSessionChange: { signedIn in
                    isSignedIn = signedIn
                },
                loginView: { YouTubeLoginView() }
            )
            if isSignedIn {
                Button(IntegrationText.string("YouTube.ImportSubscriptions") + "…") {
                    isShowingSubscriptions = true
                }
            }
            SettingsNote(text: IntegrationText.string("YouTubePlayer.Footer"))
        }
        .animation(.smooth.speed(2.0), value: isSignedIn)
        .sheet(isPresented: $isShowingSubscriptions) {
            YouTubeSubscriptionsSheet()
                .environment(feedManager)
                .frame(width: 460, height: 500)
        }
    }
}
