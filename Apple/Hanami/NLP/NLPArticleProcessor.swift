import Foundation
import NaturalLanguage

/// Every NLP pass goes through this one actor, so concurrent feed refreshes
/// share a single pair of taggers instead of each loading its own models.
actor NLPArticleProcessor {

    struct Request: Sendable {
        let articleID: Int64
        var needsSentiment = true
        var needsEntities = true
    }

    static let shared = NLPArticleProcessor()

    private static let chunkSize = 20

    private lazy var sentimentTagger = NLTagger(tagSchemes: [.sentimentScore])
    private lazy var nameTagger = NLTagger(tagSchemes: [.nameType])

    func process(
        _ requests: [Request],
        onProgress: @Sendable (Int) async -> Void = { _ in }
    ) async {
        let database = DatabaseManager.shared
        for chunk in requests.chunked(into: Self.chunkSize) {
            if Task.isCancelled || DeviceConditions.isThermallyConstrained { return }
            let articles = (try? database.articlesList(withIDs: chunk.map(\.articleID))) ?? []
            let articlesByID = Dictionary(articles.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let results = chunk.compactMap { request in
                articlesByID[request.articleID].map { analyze($0, request: request) }
            }
            try? database.applyNLPResults(results)
            await onProgress(chunk.count)
            await Task.yield()
        }
    }

    private func analyze(_ article: Article, request: Request) -> DatabaseManager.NLPArticleResult {
        let text = [article.title, article.summary ?? ""]
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        var result = DatabaseManager.NLPArticleResult(articleID: article.id)
        if request.needsSentiment {
            result.didAnalyzeSentiment = true
            result.sentimentScore = NLPProcessor.sentimentScore(for: text, using: sentimentTagger)
        }
        if request.needsEntities {
            result.didExtractEntities = true
            result.entities = NLPProcessor.extractEntities(from: text, using: nameTagger)
                .map { (name: $0.name, type: $0.type) }
        }
        return result
    }
}
