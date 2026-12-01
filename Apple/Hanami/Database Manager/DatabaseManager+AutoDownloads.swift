import Foundation
@preconcurrency import SQLite

public nonisolated extension DatabaseManager {

    var podcastAutoDownloads: Table { Table("podcast_auto_downloads") }
    var podcastAutoDownloadArticleID: SQLite.Expression<Int64> { SQLite.Expression<Int64>("article_id") }

    func createPodcastAutoDownloadsTable() throws {
        try database.run(podcastAutoDownloads.create(ifNotExists: true) { table in
            table.column(podcastAutoDownloadArticleID, primaryKey: true)
        })
    }

    func markAutoDownloaded(articleID: Int64) throws {
        try database.run(podcastAutoDownloads.insert(or: .ignore, podcastAutoDownloadArticleID <- articleID))
    }

    func unmarkAutoDownloaded(articleID: Int64) throws {
        try database.run(podcastAutoDownloads.filter(podcastAutoDownloadArticleID == articleID).delete())
    }

    func unmarkAllAutoDownloads() throws {
        try database.run(podcastAutoDownloads.delete())
    }

    func autoDownloadedArticleIDs() throws -> [Int64] {
        try database.rows(podcastAutoDownloads.select(podcastAutoDownloadArticleID))
            .map { $0[podcastAutoDownloadArticleID] }
    }
}
