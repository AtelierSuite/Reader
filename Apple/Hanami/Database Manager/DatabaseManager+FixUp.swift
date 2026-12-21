import Foundation
@preconcurrency import SQLite

public nonisolated extension DatabaseManager {

    @discardableResult
    func fixup() -> Bool {
        do {
            try database.joinableTransaction { try repairSchema() }
            return true
        } catch {
            log("DatabaseManager", "Schema repair failed: \(error)")
            return false
        }
    }

    private func repairSchema() throws {
        func apply(_ statement: String) throws {
            do {
                try database.run(statement)
            } catch where String(describing: error).contains("duplicate column name:") {
                return
            }
        }

        // feeds table
        try apply(feeds.addColumn(feedTitle, defaultValue: ""))
        try apply(feeds.addColumn(feedURL, defaultValue: ""))
        try apply(feeds.addColumn(feedSiteURL, defaultValue: ""))
        try apply(feeds.addColumn(feedDescription, defaultValue: ""))
        try apply(feeds.addColumn(feedIconURL))
        try apply(feeds.addColumn(feedLastFetched))
        try apply(feeds.addColumn(feedCategory))
        try apply(feeds.addColumn(feedIsPodcast, defaultValue: false))
        try apply(feeds.addColumn(feedIsMuted, defaultValue: false))
        try apply(feeds.addColumn(feedCustomIconURL))
        try apply(feeds.addColumn(feedAcronymIcon))
        try apply(feeds.addColumn(feedIsTitleCustomized, defaultValue: false))
        try apply(feeds.addColumn(feedIsFediverse))

        // articles table
        try apply(articles.addColumn(articleFeedID, defaultValue: 0))
        try apply(articles.addColumn(articleTitle, defaultValue: ""))
        try apply(articles.addColumn(articleURL, defaultValue: ""))
        try apply(articles.addColumn(articleAuthor))
        try apply(articles.addColumn(articleSummary))
        try apply(articles.addColumn(articleContent))
        try apply(articles.addColumn(articleImageURL))
        try apply(articles.addColumn(articleCarouselURLs))
        try apply(articles.addColumn(articlePublishedDate))
        try apply(articles.addColumn(articleIsRead, defaultValue: false))
        try apply(articles.addColumn(articleIsBookmarked, defaultValue: false))
        try apply(articles.addColumn(articleHasFullText, defaultValue: false))
        try apply(articles.addColumn(articleAudioURL))
        try apply(articles.addColumn(articleDuration))
        try apply(articles.addColumn(articleAISummary))
        try apply(articles.addColumn(articleTranslatedTitle))
        try apply(articles.addColumn(articleTranslatedText))
        try apply(articles.addColumn(articleTranslatedSummary))
        try apply(articles.addColumn(articleParserVersion, defaultValue: 0))
        try apply(articles.addColumn(articleExternalSource, defaultValue: false))
        try apply(articles.addColumn(articleCustomTitle))
        try apply(articles.addColumn(articlePreviewFetchState, defaultValue: 0))
        try apply(articles.addColumn(articlePreviewFetchedAt))

        // image_cache table
        try apply(imageCache.addColumn(imageCacheData, defaultValue: Data()))
        try apply(imageCache.addColumn(imageCachedAt, defaultValue: 0.0))

        // summary_cache table
        try apply(summaryCache.addColumn(summaryCacheContent, defaultValue: ""))

        // summary_headlines table is created in createTables. The row
        // wipe is now keyed to HeadlineSummarizer.promptVersion via
        // wipeSummaryHeadlinesIfPromptVersionChanged so a bugfix bump
        // that doesn't touch the prompt no longer discards cached rows.
        try apply(summaryHeadlines.addColumn(summaryHeadlinePartialGeneration, defaultValue: false))
        try apply(summaryHeadlines.addColumn(summaryHeadlineArticleCountAtGeneration, defaultValue: 0))

        // Drop the legacy plain-text summary cache; the carousel replaces it.
        try database.run(summaryCache.delete())

        // feed_rules table
        try apply(feedRules.addColumn(ruleFeedID, defaultValue: 0))
        try apply(feedRules.addColumn(ruleType, defaultValue: ""))
        try apply(feedRules.addColumn(ruleValue, defaultValue: ""))

        // Recreate indexes
        try apply(articles.createIndex(articleFeedID, ifNotExists: true))
        try apply(articles.createIndex(articlePublishedDate, ifNotExists: true))
        try apply(articles.createIndex(articleFeedID, articleIsRead, ifNotExists: true))
        try apply(articles.createIndex(articleIsBookmarked, ifNotExists: true))
        try apply(feedRules.createIndex(ruleFeedID, ruleType, ifNotExists: true))
        try apply(listRules.createIndex(listRuleListID, listRuleType, ifNotExists: true))

        // lists table
        try apply(lists.addColumn(listName, defaultValue: ""))
        try apply(lists.addColumn(listIcon, defaultValue: "newspaper"))
        try apply(lists.addColumn(listDisplayStyle))
        try apply(lists.addColumn(listSortOrder, defaultValue: 0))

        // list_feeds table
        try apply(listFeeds.addColumn(listFeedListID, defaultValue: 0))
        try apply(listFeeds.addColumn(listFeedFeedID, defaultValue: 0))

        // list_rules table
        try apply(listRules.addColumn(listRuleListID, defaultValue: 0))
        try apply(listRules.addColumn(listRuleType, defaultValue: ""))
        try apply(listRules.addColumn(listRuleValue, defaultValue: ""))

        // bookmark_folders table
        try apply(bookmarkFolders.addColumn(bookmarkFolderName, defaultValue: ""))
        try apply(bookmarkFolders.addColumn(bookmarkFolderIcon, defaultValue: "bookmark"))
        try apply(bookmarkFolders.addColumn(bookmarkFolderDisplayStyle))
        try apply(bookmarkFolders.addColumn(bookmarkFolderSortOrder, defaultValue: 0))
        try apply(bookmarkFolders.addColumn(bookmarkFolderParentID))

        // Discover: last accessed & reading event tracking
        try apply(articles.addColumn(articleLastAccessed))
        try apply(articles.addColumn(articleFirstOpenedAt))
        try apply(articles.addColumn(articleOpenCount, defaultValue: 0))

        // NLP columns on articles
        try apply(articles.addColumn(articleSentimentScore))
        try apply(articles.addColumn(articleSentimentProcessed, defaultValue: false))
        try apply(articles.addColumn(articleEntitiesProcessed, defaultValue: false))
        try apply(articles.addColumn(articleSimilarComputed, defaultValue: false))

        // Podcast download & transcription columns
        try apply(articles.addColumn(articleDownloadPath))
        try apply(articles.addColumn(articleTranscriptJSON))
        try backfillTranscriptSearchText()

        // Comments cache marker on articles
        try apply(articles.addColumn(articleCommentsFetchedAt))

        // comments table
        try apply(comments.create(ifNotExists: true) { table in
            table.column(commentID, primaryKey: .autoincrement)
            table.column(commentArticleID, defaultValue: 0)
            table.column(commentRank, defaultValue: 0)
            table.column(commentAuthor, defaultValue: "")
            table.column(commentBody, defaultValue: "")
            table.column(commentCreatedDate)
            table.column(commentSourceURL)
        })
        try apply(comments.createIndex(commentArticleID, ifNotExists: true))

        // nlp_entities table
        try apply(nlpEntities.create(ifNotExists: true) { table in
            table.column(nlpEntityID, primaryKey: .autoincrement)
            table.column(nlpEntityArticleID, defaultValue: 0)
            table.column(nlpEntityName, defaultValue: "")
            table.column(nlpEntityType, defaultValue: "")
        })
        try apply(nlpEntities.createIndex(nlpEntityArticleID, ifNotExists: true))
        try apply(nlpEntities.createIndex(nlpEntityType, nlpEntityName, ifNotExists: true))

        // similar_articles table
        try apply(similarArticles.create(ifNotExists: true) { table in
            table.column(similarSourceID, defaultValue: 0)
            table.column(similarTargetID, defaultValue: 0)
            table.column(similarDistance, defaultValue: 0.0)
            table.column(similarRank, defaultValue: 0)
            table.primaryKey(similarSourceID, similarTargetID)
        })
        try apply(similarArticles.createIndex(similarSourceID, ifNotExists: true))

        // content_overrides table
        try apply(contentOverrides.create(ifNotExists: true) { table in
            table.column(coFeedID, primaryKey: true, references: feeds, feedID)
            table.column(coEnabled, defaultValue: false)
            table.column(coTitleField, defaultValue: "default")
            table.column(coBodyField, defaultValue: "default")
            table.column(coAuthorField, defaultValue: "default")
        })
        try apply(contentOverrides.addColumn(coEnabled, defaultValue: false))
        try apply(contentOverrides.addColumn(coTitleField, defaultValue: "default"))
        try apply(contentOverrides.addColumn(coBodyField, defaultValue: "default"))
        try apply(contentOverrides.addColumn(coAuthorField, defaultValue: "default"))

        // bookmark_folders table
        try apply(bookmarkFolders.addColumn(bookmarkFolderOpenMode))
        try apply(bookmarkFolders.addColumn(bookmarkFolderMarksReadOnOpen))

        // bookmark_tags tables
        try apply(bookmarkTags.create(ifNotExists: true) { table in
            table.column(bookmarkTagID, primaryKey: .autoincrement)
            table.column(bookmarkTagName)
            table.column(bookmarkTagNormalizedName, unique: true)
            table.column(bookmarkTagIsAutomatic, defaultValue: false)
        })
        try apply(bookmarkTagItems.create(ifNotExists: true) { table in
            table.column(bookmarkTagItemTagID)
            table.column(bookmarkTagItemArticleID)
            table.primaryKey(bookmarkTagItemTagID, bookmarkTagItemArticleID)
        })
        try apply(bookmarkTagItems.createIndex(bookmarkTagItemArticleID, ifNotExists: true))

        // feed_refresh_metrics table
        try apply(feedRefreshMetrics.create(ifNotExists: true) { table in
            table.column(metricFeedID, primaryKey: true, references: feeds, feedID)
            table.column(metricLastDurationMs, defaultValue: 0)
            table.column(metricAverageDurationMs, defaultValue: 0.0)
            table.column(metricSampleCount, defaultValue: 0)
            table.column(metricLastRecordedAt, defaultValue: 0.0)
        })

        // reading_events table & backfill from existing last_accessed timestamps
        try apply(readingEvents.create(ifNotExists: true) { table in
            table.column(readingEventID, primaryKey: .autoincrement)
            table.column(readingEventArticleID)
            table.column(readingEventFeedID)
            table.column(readingEventOpenedAt)
        })
        try apply(readingEvents.createIndex(readingEventOpenedAt, ifNotExists: true))
        try apply(readingEvents.createIndex(readingEventArticleID, readingEventOpenedAt, ifNotExists: true))
        try backfillReadingTracking()
    }

    func migrateReadingTracking() {
        _ = try? database.run(articles.addColumn(articleFirstOpenedAt))
        _ = try? database.run(articles.addColumn(articleOpenCount, defaultValue: 0))
        try? backfillReadingTracking()
    }

    private func backfillReadingTracking() throws {
        try database.run("""
            UPDATE articles
            SET first_opened_at = last_accessed,
                open_count = CASE WHEN open_count > 0 THEN open_count ELSE 1 END
            WHERE last_accessed IS NOT NULL AND first_opened_at IS NULL
            """)
        guard try database.scalar(readingEvents.count) == 0 else { return }
        try database.run("""
            INSERT INTO reading_events (article_id, feed_id, opened_at)
            SELECT id, feed_id, COALESCE(first_opened_at, last_accessed)
            FROM articles
            WHERE COALESCE(first_opened_at, last_accessed) IS NOT NULL
              AND NOT EXISTS (SELECT 1 FROM reading_events)
            """)
    }
}
