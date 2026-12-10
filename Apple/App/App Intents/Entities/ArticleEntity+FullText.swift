import Foundation
import Hanami
import os

extension ArticleEntity {

    /// With a timeout, gives up waiting and returns nil; the extraction keeps
    /// running so its cached text is ready next time.
    static func fullText(forArticleID articleID: Int64, timeout: Duration? = nil) async -> String? {
        guard let timeout else { return await extractText(forArticleID: articleID) }
        return await withCheckedContinuation { continuation in
            let resumed = OSAllocatedUnfairLock(initialState: false)
            let finish: @Sendable (String?) -> Void = { text in
                let isFirst = resumed.withLock { alreadyResumed in
                    defer { alreadyResumed = true }
                    return !alreadyResumed
                }
                if isFirst { continuation.resume(returning: text) }
            }
            Task { finish(await extractText(forArticleID: articleID)) }
            Task {
                try? await Task.sleep(for: timeout)
                finish(nil)
            }
        }
    }

    private static func extractText(forArticleID articleID: Int64) async -> String? {
        guard let storedArticle = try? DatabaseManager.shared.article(byID: articleID) else {
            return nil
        }
        let extracted = await ContentResolver(article: storedArticle).extract()
        guard let text = extracted.text, !text.isEmpty else { return nil }
        return ContentBlock.plainText(from: text)
    }
}
