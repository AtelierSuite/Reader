import Foundation
import Hanami

extension YouTubePlayerScripts {

    /// Ad state is driven by a `MutationObserver` on the player's `class`.
    static let playbackEventBridge = """
    (function() {
        var lastTimeBucket = -1;
        var lastAdSig = '';
        var lastIsAd = null;
        function send(payload) {
            if (payload.event !== 'ad' && ('currentTime' in payload || 'duration' in payload)) {
                sendAd(false);
                if (lastIsAd) {
                    delete payload.currentTime;
                    delete payload.duration;
                }
            }
            try {
                window.webkit.messageHandlers.\(playbackMessageHandlerName)
                    .postMessage(payload);
            } catch (e) {}
        }
        // Re-emits current state. Used by the native side after re-attaching the
        // message handler to a WebView whose initial events already fired.
        window.__ytPrimePlayback = function() {
            sendAd(true);
            var videos = document.querySelectorAll('video');
            for (var i = 0; i < videos.length; i++) {
                var v = videos[i];
                send({
                    event: v.paused ? 'pause' : 'play',
                    currentTime: isFinite(v.currentTime) ? v.currentTime : 0,
                    duration: isFinite(v.duration) ? v.duration : 0,
                    rate: v.playbackRate
                });
                send({
                    event: 'meta',
                    videoWidth: v.videoWidth || 0,
                    videoHeight: v.videoHeight || 0,
                    duration: isFinite(v.duration) ? v.duration : 0
                });
            }
        };
        function snapshotAd() {
            var p = document.querySelector('.html5-video-player');
            var isAd = !!(p && p.classList.contains('ad-showing'));
            var skipBtn = isAd ? \(findSkipButtonExpression) : null;
            var advLink = isAd ? document.querySelector(
                '.ytp-ad-visit-advertiser-button, .ytp-ad-button,'
                + ' a[class*="visit-advertiser"], .ytp-ad-overlay-link'
            ) : null;
            var advURL = advLink
                ? (advLink.href || advLink.getAttribute('href') || '') : '';
            return { isAd: isAd, adSkippable: !!skipBtn, advertiserURL: advURL };
        }
        function sendAd(force) {
            var s = snapshotAd();
            var sig = (s.isAd ? '1' : '0') + ':'
                + (s.adSkippable ? '1' : '0') + ':' + s.advertiserURL;
            if (!force && sig === lastAdSig) return;
            lastAdSig = sig;
            if (lastIsAd !== null && lastIsAd !== s.isAd
                && window.__yt && window.__yt.userPaused !== true
                && typeof window.__yt.armAutoplay === 'function') {
                window.__yt.armAutoplay(8000);
            }
            lastIsAd = s.isAd;
            send({ event: 'ad', isAd: s.isAd,
                adSkippable: s.adSkippable, advertiserURL: s.advertiserURL });
        }
        function timeResolution(time) {
            var starts = window.__ytPreciseTimeStarts;
            if (!starts) return 1;
            for (var index = 0; index < starts.length; index++) {
                if (time >= starts[index] - 2 && time < starts[index] + 1) return 4;
            }
            return 1;
        }
        function meta(video) {
            var w = video.videoWidth || 0;
            var h = video.videoHeight || 0;
            var d = isFinite(video.duration) ? video.duration : 0;
            send({ event: 'meta', videoWidth: w, videoHeight: h, duration: d });
        }
        function attachVideo(video) {
            if (!video || video.__ytPlaybackAttached) return;
            video.__ytPlaybackAttached = true;
            var add = window.__yt.addListener;
            add(video, 'play', function() {
                send({ event: 'play',
                    currentTime: isFinite(video.currentTime) ? video.currentTime : 0,
                    duration: isFinite(video.duration) ? video.duration : 0,
                    rate: video.playbackRate });
            });
            add(video, 'playing', function() {
                send({ event: 'playing', currentTime: video.currentTime });
            });
            add(video, 'pause', function() {
                send({ event: 'pause', currentTime: video.currentTime });
            });
            add(video, 'waiting', function() { send({ event: 'buffering' }); });
            add(video, 'ended', function() { send({ event: 'ended' }); });
            add(video, 'seeked', function() {
                lastTimeBucket = -1;
                send({ event: 'seek', currentTime: video.currentTime });
            });
            add(video, 'ratechange', function() {
                send({ event: 'rate', rate: video.playbackRate });
            });
            add(video, 'durationchange', function() {
                send({ event: 'duration', duration: video.duration || 0 });
            });
            add(video, 'loadedmetadata', function() { meta(video); });
            add(video, 'resize', function() { meta(video); });
            // One event a second is enough for the seek bar. Near a segment the
            // native side wants skipped, quarter seconds keep the skip on time.
            add(video, 'timeupdate', function() {
                if (snapshotAd().isAd) return;
                var time = video.currentTime;
                var resolution = timeResolution(time);
                var bucket = Math.floor(time * resolution) / resolution;
                if (bucket === lastTimeBucket) return;
                lastTimeBucket = bucket;
                send({ event: 'time', currentTime: time });
            });
            meta(video);
            send({ event: video.paused ? 'pause' : 'play',
                currentTime: video.currentTime,
                duration: video.duration || 0,
                rate: video.playbackRate });
        }
        function scan() {
            sendAd(false);
            document.querySelectorAll('video').forEach(attachVideo);
        }
        window.__yt.onMutation(scan);
        function attachAdObserver() {
            var p = document.querySelector('.html5-video-player');
            if (!p || p.__ytAdSignalObserved) return;
            p.__ytAdSignalObserved = true;
            var obs = new MutationObserver(function() { sendAd(false); });
            obs.observe(p, { attributes: true, attributeFilter: ['class'] });
            // The skip button appears as a child after the ad-showing class
            // flips, so observe subtree mutations to refresh `adSkippable` and
            // the advertiser URL when the DOM updates.
            var adSendScheduled = false;
            var sub = new MutationObserver(function() {
                if (!p.classList.contains('ad-showing') || adSendScheduled) return;
                adSendScheduled = true;
                setTimeout(function() {
                    adSendScheduled = false;
                    sendAd(false);
                }, 250);
            });
            sub.observe(p, { childList: true, subtree: true });
            sendAd(true);
        }
        window.__yt.onMutation(attachAdObserver);
    })();
    """
}
