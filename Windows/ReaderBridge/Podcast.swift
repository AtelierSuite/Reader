import Foundation
import Hanami

@MainActor
enum Podcast {

    static var downloadsURL: URL {
        AppGroup.storageURL.appendingPathComponent("PodcastDownloads", isDirectory: true)
    }

    static func episode(_ article: Article, feed: Feed?) -> [String: Any] {
        let source = [article.summary, article.content].compactMap { $0 }.first { !$0.isEmpty }
        let notes = source.map { ContentBlock.parse($0).map(Encoding.block) } ?? []
        return [
            "audioURL": article.audioURL ?? NSNull(),
            "duration": article.duration ?? NSNull(),
            "artworkURL": article.imageURL ?? feed.flatMap(Encoding.iconURL(for:)) ?? NSNull(),
            "feedTitle": feed?.title ?? "",
            "notes": notes,
            "transcript": transcript(article.id) ?? NSNull(),
            "downloadPath": downloadPath(article.id) ?? NSNull(),
            "downloadsFolder": downloadsURL.path,
        ]
    }

    static func transcript(_ articleID: Int64) -> [[String: Any]]? {
        guard let segments = try? DatabaseManager.shared.cachedTranscript(for: articleID), !segments.isEmpty else {
            return nil
        }
        return segments.map { segment in
            [
                "start": segment.start,
                "end": segment.end,
                "text": segment.text,
                "speaker": segment.speaker ?? NSNull(),
            ]
        }
    }

    static func downloadPath(_ articleID: Int64) -> String? {
        guard let relative = try? DatabaseManager.shared.downloadPath(for: articleID) else { return nil }
        let url = downloadsURL.appendingPathComponent(relative)
        return FileManager.default.fileExists(atPath: url.path) ? url.path : nil
    }

    /// The host writes downloads into `downloadsURL`; the database keeps the path within it, as on Apple platforms.
    static func setDownloadPath(_ relative: String?, for articleID: Int64) throws {
        try DatabaseManager.shared.setDownloadPath(relative, for: articleID)
    }

    static func storageUsed() -> Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: downloadsURL, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]
        ) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in enumerator {
            if let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
               values.isRegularFile == true, let size = values.fileSize {
                total += Int64(size)
            }
        }
        return total
    }

    static func deleteAllDownloads() throws {
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: downloadsURL.path) {
            try fileManager.removeItem(at: downloadsURL)
            try fileManager.createDirectory(at: downloadsURL, withIntermediateDirectories: true)
        }
        let database = DatabaseManager.shared
        for id in (try? database.downloadedArticleIDs()) ?? [] {
            try? database.setDownloadPath(nil, for: id)
            try? database.clearCachedTranscript(for: id)
        }
        try? database.unmarkAllAutoDownloads()
    }
}
