import Foundation
@preconcurrency import SQLite

public nonisolated extension DatabaseManager {

    // MARK: - Download Path

    func setDownloadPath(_ path: String?, for articleId: Int64) throws {
        let target = articles.filter(articleID == articleId)
        try database.run(target.update(articleDownloadPath <- path))
    }

    func downloadPath(for articleId: Int64) throws -> String? {
        let query = articles.filter(articleID == articleId)
        guard let row = try database.pluck(query) else { return nil }
        return row[articleDownloadPath]
    }

    func downloadedArticleIDs() throws -> [Int64] {
        let query = articles.filter(articleDownloadPath != nil).select(articleID)
        return try database.rows(query).map { $0[articleID] }
    }

    func downloadedArticlePaths() throws -> [(id: Int64, path: String)] {
        let query = articles.filter(articleDownloadPath != nil).select(articleID, articleDownloadPath)
        return try database.rows(query).compactMap { row in
            guard let path = row[articleDownloadPath] else { return nil }
            return (row[articleID], path)
        }
    }
}
