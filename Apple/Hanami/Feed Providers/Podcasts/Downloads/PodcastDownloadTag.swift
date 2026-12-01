import Foundation

/// Carried in a download task's description, which the system keeps across app launches.
nonisolated struct PodcastDownloadTag: Sendable {

    let articleID: Int64
    let isAutomatic: Bool

    init(articleID: Int64, isAutomatic: Bool) {
        self.articleID = articleID
        self.isAutomatic = isAutomatic
    }

    init?(taskDescription: String?) {
        guard let parts = taskDescription?.split(separator: ":"),
              let first = parts.first, let articleID = Int64(first) else { return nil }
        self.articleID = articleID
        self.isAutomatic = parts.dropFirst().first == "automatic"
    }

    var taskDescription: String {
        isAutomatic ? "\(articleID):automatic" : "\(articleID)"
    }
}
