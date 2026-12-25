import Foundation
@preconcurrency import SQLite

public nonisolated struct ArticleInsertData: Sendable {
    public var author: String?
    public var summary: String?
    public var content: String?
    public var imageURL: String?
    public var carouselImageURLs: [String] = []
    public var publishedDate: Date?
    public var audioURL: String?
    public var duration: Int?
    public var score: Int?
    public var commentCount: Int?
    public var filmMetadata: LetterboxdFilmMetadata?

    public init(
        author: String? = nil,
        summary: String? = nil,
        content: String? = nil,
        imageURL: String? = nil,
        carouselImageURLs: [String] = [],
        publishedDate: Date? = nil,
        audioURL: String? = nil,
        duration: Int? = nil,
        score: Int? = nil,
        commentCount: Int? = nil,
        filmMetadata: LetterboxdFilmMetadata? = nil
    ) {
        self.author = author
        self.summary = summary
        self.content = content
        self.imageURL = imageURL
        self.carouselImageURLs = carouselImageURLs
        self.publishedDate = publishedDate
        self.audioURL = audioURL
        self.duration = duration
        self.score = score
        self.commentCount = commentCount
        self.filmMetadata = filmMetadata
    }
}

public nonisolated struct ArticleInsertItem: Sendable {
    public var title: String
    public var url: String
    public var data: ArticleInsertData

    public init(title: String, url: String, data: ArticleInsertData) {
        self.title = title
        self.url = url
        self.data = data
    }
}

public nonisolated extension DatabaseManager {

    /// `undatedFallbackDate` dates undated items by feed order so date sorting preserves it;
    /// `nil` keeps them undated, e.g. for scraped Web Feeds.
    @discardableResult
    func insertArticles(
        feedID fid: Int64,
        articles items: [ArticleInsertItem],
        undatedFallbackDate: Date? = nil
    ) throws -> [Int64] {
        guard !items.isEmpty else { return [] }
        let cutoffDate = articleCutoffDate()
        var insertedIDs: [Int64] = []
        try database.transaction {
            insertedIDs = try insertArticleItems(
                feedID: fid,
                items: items,
                cutoffDate: cutoffDate,
                undatedFallbackDate: undatedFallbackDate
            )
        }
        return insertedIDs
    }

    private func articleCutoffDate() -> Date? {
        let cutoffTimestamp = UserDefaults.standard.double(forKey: "Content.CutoffDate")
        return cutoffTimestamp > 0 ? Date(timeIntervalSince1970: cutoffTimestamp) : nil
    }

    private func insertArticleItems(
        feedID fid: Int64,
        items: [ArticleInsertItem],
        cutoffDate: Date?,
        undatedFallbackDate: Date? = nil
    ) throws -> [Int64] {
        var insertedIDs: [Int64] = []
        let hasPendingStatuses = hasPendingItemStatuses()
        for (itemIndex, item) in items.enumerated() {
            if let cutoff = cutoffDate, let published = item.data.publishedDate,
               published < cutoff {
                continue
            }
            let fallbackDate = undatedFallbackDate?
                .addingTimeInterval(-Double(itemIndex))
            let publishedDate = item.data.publishedDate ?? fallbackDate
            let carouselValue = item.data.carouselImageURLs.isEmpty
                ? nil : item.data.carouselImageURLs.joined(separator: "\n")
            let rowid = try database.run(articles.insert(or: .ignore,
                articleFeedID <- fid,
                articleTitle <- item.title,
                articleURL <- item.url,
                articleAuthor <- item.data.author,
                articleSummary <- item.data.summary,
                articleContent <- item.data.content,
                articleImageURL <- item.data.imageURL,
                articleCarouselURLs <- carouselValue,
                articlePublishedDate <- publishedDate?.timeIntervalSince1970,
                articleIsRead <- false,
                articleIsBookmarked <- false,
                articleAudioURL <- item.data.audioURL,
                articleDuration <- item.data.duration,
                articleScore <- item.data.score,
                articleCommentCount <- item.data.commentCount,
                articleFilmMetadata <- item.data.filmMetadata?.encodedJSON()
            ))
            if database.changes > 0 {
                insertedIDs.append(rowid)
                if hasPendingStatuses {
                    try applyPendingItemStatus(toInsertedArticleWithURL: item.url)
                }
            } else {
                if let published = item.data.publishedDate {
                    try backfillPublishedDate(url: item.url, publishedDate: published)
                }
                if item.data.score != nil || item.data.commentCount != nil {
                    try updateEngagementStats(url: item.url, score: item.data.score, commentCount: item.data.commentCount)
                }
            }
        }
        return insertedIDs
    }

    func migrateArticleEngagementColumns() {
        _ = try? database.run(articles.addColumn(articleScore))
        _ = try? database.run(articles.addColumn(articleCommentCount))
        _ = try? database.run(articles.addColumn(articleFilmMetadata))
    }

    private func updateEngagementStats(url: String, score: Int?, commentCount: Int?) throws {
        let target = articles.filter(articleURL == url)
        var setters: [Setter] = []
        if let score { setters.append(articleScore <- score) }
        if let commentCount { setters.append(articleCommentCount <- commentCount) }
        guard !setters.isEmpty else { return }
        try database.run(target.update(setters))
    }

    private func backfillPublishedDate(url: String, publishedDate: Date) throws {
        let undatedArticle = articles.filter(
            articleURL == url && articlePublishedDate == nil
        )
        try database.run(undatedArticle.update(
            articlePublishedDate <- publishedDate.timeIntervalSince1970
        ))
    }
}
