import Foundation

public nonisolated struct YouTubeSubscription: Identifiable, Sendable, Hashable {
    public let channelID: String
    public let title: String
    public let handle: String?
    public let avatarURL: URL?

    public var id: String { channelID }

    public var feedURL: String {
        "https://www.youtube.com/feeds/videos.xml?channel_id=\(channelID)"
    }

    public var channelURL: String {
        "https://www.youtube.com/channel/\(channelID)"
    }

    public init(channelID: String, title: String, handle: String?, avatarURL: URL? = nil) {
        self.channelID = channelID
        self.title = title
        self.handle = handle
        self.avatarURL = avatarURL
    }
}
