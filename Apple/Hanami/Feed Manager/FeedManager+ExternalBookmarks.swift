import Foundation

public extension FeedManager {

    func addExternalBookmark(url: String) async {
        let title = URL(string: url)?.host() ?? url
        let tags = BookmarkAutoTagger.suggestedTags(title: title, url: url)
        let database = database
        let articleID = await Task.detached(priority: .userInitiated) { () -> Int64? in
            guard let articleID = try? database.insertExternalBookmark(
                url: url, title: title, folderID: nil
            ) else { return nil }
            for tag in tags {
                try? database.addBookmarkTag(named: tag, toArticleID: articleID, isAutomatic: true)
            }
            return articleID
        }.value
        guard let articleID else { return }
        bumpDataRevision()
        if let article = article(byID: articleID) {
            onBookmarkAdded?(article)
        }
        if await BookmarkPreviewResolver.resolvePreview(forArticleID: articleID, url: url) != nil {
            bumpDataRevision()
        }
    }
}
