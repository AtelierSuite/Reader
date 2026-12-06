import Foundation
import Hanami
@testable import YouTubePage

@MainActor
enum YouTube {

    static func player(for article: Article) -> [String: Any] {
        let description = article.hasMeaningfulSummary ? (article.summary ?? article.content) : nil
        return [
            "url": article.url,
            "userAgent": sakuraUserAgent,
            "consentCookie": youTubeConsentCookie,
            "documentStart": [
                YouTubePlayerScripts.mediaIsolationBootstrap,
                YouTubePlayerScripts.playbackDiagnostics,
                YouTubePlayerScripts.pipEventBridge,
                YouTubePlayerScripts.pageEnvironmentMask,
                YouTubePlayerStyles.injectionScript(css: YouTubePlayerStyles.css),
                YouTubePlayerScripts.playbackPolicy,
                YouTubePlayerScripts.playbackOwnership + YouTubePlayerScripts.mediaSessionPlaybackStateBridge
                    + YouTubePlayerScripts.mediaSessionUserActionBridge,
                YouTubePlayerScripts.pipAdControls,
            ],
            "documentEnd": [
                YouTubePlayerScripts.autoplayArmer,
                YouTubePlayerScripts.autoPipTargetBridge,
                YouTubePlayerScripts.inactivitySuppressor,
                YouTubePlayerScripts.playbackEventBridge,
                YouTubePlayerScripts.initialAutoplayKick,
            ],
            "styles": YouTubePlayerStyles.injectionScript(css: YouTubePlayerStyles.css),
            "autoplayKick": YouTubePlayerScripts.nativeAutoplayKick,
            "skipAd": YouTubePlayerScripts.skipAd,
            "extractChapters": YouTubePlayerScripts.extractChapters,
            "resumePosition": SponsorBlockClient.extractVideoID(from: article.url)
                .flatMap(YouTubePlaybackPositionStore.position(forVideoID:)) ?? NSNull(),
            "description": description.map(ContentBlock.stripMarkdown) ?? NSNull(),
        ]
    }

    static func savePosition(url: String, position: Double, duration: Double) {
        guard let videoID = SponsorBlockClient.extractVideoID(from: url) else { return }
        YouTubePlaybackPositionStore.save(position: position, duration: duration, forVideoID: videoID)
    }
}
