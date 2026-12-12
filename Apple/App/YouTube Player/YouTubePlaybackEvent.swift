import WebKit
import Hanami

/// Sendable representation of a single message from the YouTube WebView's
/// playback event bridge.
nonisolated struct PlaybackEvent: Sendable {

    enum Kind: String, Sendable {
        case play
        case playing
        case pause
        case buffering
        case ended
        case seek
        case time
        case duration
        case rate
        case meta
        case advertisement = "ad"
        case upcoming
    }

    let kind: Kind
    let currentTime: Double?
    let duration: Double?
    let videoWidth: Double?
    let videoHeight: Double?
    let isAd: Bool?
    let adSkippable: Bool?
    let advertiserURL: String?
    let isUpcoming: Bool?
    let scheduledStart: Double?
    let isPremiere: Bool?
    let title: String?
    let author: String?

    @MainActor
    init?(message: WKScriptMessage) {
        guard let dict = message.body as? [String: Any],
              let raw = dict["event"] as? String,
              let kind = Kind(rawValue: raw) else { return nil }
        self.kind = kind
        self.currentTime = (dict["currentTime"] as? Double).flatMap { $0.isFinite ? $0 : nil }
        self.duration = (dict["duration"] as? Double).flatMap { $0.isFinite ? $0 : nil }
        self.videoWidth = (dict["videoWidth"] as? Double).flatMap { $0.isFinite ? $0 : nil }
        self.videoHeight = (dict["videoHeight"] as? Double).flatMap { $0.isFinite ? $0 : nil }
        self.isAd = dict["isAd"] as? Bool
        self.adSkippable = dict["adSkippable"] as? Bool
        self.advertiserURL = dict["advertiserURL"] as? String
        self.isUpcoming = dict["isUpcoming"] as? Bool
        self.scheduledStart = (dict["scheduledStart"] as? Double).flatMap { $0.isFinite ? $0 : nil }
        self.isPremiere = dict["isPremiere"] as? Bool
        self.title = dict["title"] as? String
        self.author = dict["author"] as? String
    }
}
