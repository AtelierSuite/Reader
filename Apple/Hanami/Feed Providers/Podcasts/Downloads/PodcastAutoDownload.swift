import Foundation

public nonisolated enum PodcastAutoDownload {

    public static let enabledKey = "Podcast.AutoDownload.Enabled"
    public static let keepCountKey = "Podcast.AutoDownload.KeepCount"

    public static let keepAll = 0
    public static let keepCountOptions = [1, 2, 3, 5, keepAll]
    public static let defaultKeepCount = 3

    /// Bounds how much one refresh can queue when a show republishes its back catalogue.
    static let newEpisodeLimitPerRefresh = 5

    public static var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: enabledKey)
    }

    /// `nil` keeps every automatically downloaded episode.
    static var keepLimit: Int? {
        let stored = UserDefaults.standard.object(forKey: keepCountKey) as? Int ?? defaultKeepCount
        return stored == keepAll ? nil : max(1, stored)
    }
}
