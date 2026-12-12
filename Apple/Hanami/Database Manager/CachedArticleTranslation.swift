import Foundation

public struct CachedArticleTranslation: Sendable {
    public let title: String?
    public let text: String?
    public let summary: String?
    public let sourceLanguage: String?
    public let targetLanguage: String?

    public nonisolated init(
        title: String?,
        text: String?,
        summary: String?,
        sourceLanguage: String? = nil,
        targetLanguage: String? = nil
    ) {
        self.title = title
        self.text = text
        self.summary = summary
        self.sourceLanguage = sourceLanguage
        self.targetLanguage = targetLanguage
    }
}
