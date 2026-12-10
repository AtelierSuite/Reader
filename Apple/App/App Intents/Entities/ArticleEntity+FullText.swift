import Foundation
import Hanami

extension ArticleEntity {

    static func fullText(forArticleID articleID: Int64) async -> String? {
        guard let storedArticle = try? DatabaseManager.shared.article(byID: articleID) else {
            return nil
        }
        let extracted = await ContentResolver(article: storedArticle).extract()
        guard let text = extracted.text, !text.isEmpty else { return nil }
        return ContentBlock.plainText(from: text)
    }
}
