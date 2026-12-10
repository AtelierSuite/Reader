import Foundation

extension YouTubePlayerScripts {

    /// Premieres and scheduled streams have no media yet, so the page only shows an
    /// offline slate. Reports that state, and the title oEmbed leaves out for them.
    static let upcomingBroadcastBridge = """
    (function() {
        if (!window.__yt || window.__yt.upcomingBridgeInstalled) return;
        window.__yt.upcomingBridgeInstalled = true;
        var lastSignature = null;
        var blockedAutoplay = false;
        var pollTimer = null;
        function send(payload) {
            try {
                window.webkit.messageHandlers.\(playbackMessageHandlerName)
                    .postMessage(payload);
            } catch (e) {}
        }
        function currentVideoID() {
            try { return new URL(location.href).searchParams.get('v'); } catch (e) { return null; }
        }
        function matches(response, videoID) {
            return response && response.videoDetails
                && (!videoID || response.videoDetails.videoId === videoID);
        }
        function playerResponse() {
            var videoID = currentVideoID();
            var player = document.getElementById('movie_player');
            try {
                if (player && typeof player.getPlayerResponse === 'function') {
                    var live = player.getPlayerResponse();
                    if (matches(live, videoID)) return live;
                }
            } catch (e) {}
            var initial = window.ytInitialPlayerResponse;
            return matches(initial, videoID) ? initial : null;
        }
        function scheduledStart(response) {
            var status = response.playabilityStatus || {};
            var streamability = (status.liveStreamability || {}).liveStreamabilityRenderer || {};
            var slate = (streamability.offlineSlate || {}).liveStreamOfflineSlateRenderer || {};
            var start = Number(slate.scheduledStartTime) || 0;
            if (start > 0) return start;
            var microformat = (response.microformat || {}).playerMicroformatRenderer || {};
            var parsed = Date.parse((microformat.liveBroadcastDetails || {}).startTimestamp || '');
            return isFinite(parsed) ? parsed / 1000 : 0;
        }
        function pauseAll() {
            document.querySelectorAll('video').forEach(function(video) {
                if (!video.paused) window.__yt.pauseVideo(video);
            });
        }
        function check() {
            var response = playerResponse();
            if (!response) return;
            var details = response.videoDetails;
            var status = (response.playabilityStatus || {}).status;
            var isUpcoming = details.isUpcoming === true || status === 'LIVE_STREAM_OFFLINE';
            var payload = {
                event: 'upcoming',
                isUpcoming: isUpcoming,
                scheduledStart: isUpcoming ? scheduledStart(response) : 0,
                isPremiere: details.isLiveContent !== true,
                title: details.title || '',
                author: details.author || ''
            };
            var signature = JSON.stringify(payload);
            if (isUpcoming) {
                if (!window.__yt.autoplayBlocked) {
                    window.__yt.autoplayBlocked = true;
                    blockedAutoplay = true;
                }
                pauseAll();
                if (!pollTimer) pollTimer = setInterval(check, 10000);
            } else {
                if (pollTimer) { clearInterval(pollTimer); pollTimer = null; }
                if (blockedAutoplay) {
                    blockedAutoplay = false;
                    window.__yt.autoplayBlocked = false;
                    if (lastSignature !== null && typeof window.__yt.armAutoplay === 'function') {
                        window.__yt.armAutoplay(8000);
                    }
                }
            }
            if (signature === lastSignature) return;
            lastSignature = signature;
            send(payload);
        }
        window.__ytPrimeUpcoming = function() {
            lastSignature = null;
            check();
        };
        window.__yt.onMutation(check);
        window.addEventListener('yt-navigate-finish', check);
        window.addEventListener('yt-page-data-updated', check);
        setTimeout(check, 1000);
        setTimeout(check, 3000);
    })();
    """
}
