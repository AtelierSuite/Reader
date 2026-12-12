import SwiftUI
import Hanami
#if !os(visionOS)
@preconcurrency import Translation

extension ArticleDetailView {

    private var translationSampleText: String {
        if showingSummary, let summarizedText, !summarizedText.isEmpty {
            return summarizedText
        }
        let bodySource = extractedText ?? article.summary ?? ""
        return "\(article.title)\n\(bodySource)"
    }

    func triggerTranslation() {
        translationController.isPresented = true
        let sample = translationSampleText
        Task {
            await translationController.prepareAndTrigger(sampleText: sample)
        }
    }

    func selectTranslationSourceLanguage(_ language: Locale.Language) {
        translationController.isPresented = true
        let sample = translationSampleText
        Task {
            await translationController.prepareAndTrigger(
                sampleText: sample,
                overrideSource: language
            )
        }
    }

    func selectTranslationTargetLanguage(_ language: Locale.Language) {
        translationController.isPresented = true
        let sample = translationSampleText
        Task {
            await translationController.prepareAndTrigger(
                sampleText: sample,
                overrideTarget: language
            )
        }
    }

    func dismissTranslation() {
        withAnimation(.smooth.speed(2.0)) {
            showingTranslation = false
            translationController.dismiss()
        }
    }

    func handleTranslation(session: TranslationSession) async {
        isTranslating = true
        defer { isTranslating = false }

        if showingSummary, let summarizedText {
            guard !summarizedText.isEmpty else { return }
            do {
                let response = try await session.translate(summarizedText)
                translatedSummary = response.targetText
                translationController.recordCompletedLanguages(
                    source: response.sourceLanguage,
                    target: response.targetLanguage
                )
                showingTranslation = true
                if !article.isEphemeral {
                    try? DatabaseManager.shared.cacheTranslatedSummary(
                        response.targetText,
                        sourceLanguage: translationController.sourceLanguage?.minimalIdentifier,
                        targetLanguage: translationController.targetLanguage?.minimalIdentifier,
                        for: article.id
                    )
                }
            } catch {
                translationController.recordError(error)
            }
        } else {
            let source = extractedText ?? article.summary ?? ""
            guard !ContentBlock.plainText(from: source).isEmpty else { return }
            do {
                let result = try await ContentBlock.translateArticleContent(
                    title: article.title, markerText: source, session: session
                )
                translatedTitle = result.title
                translatedText = result.text
                translationController.recordCompletedLanguages(
                    source: result.sourceLanguage,
                    target: result.targetLanguage
                )
                hasCachedTranslation = true
                showingTranslation = true
                if !article.isEphemeral {
                    try? DatabaseManager.shared.cacheArticleTranslation(
                        title: result.title,
                        text: result.text,
                        sourceLanguage: translationController.sourceLanguage?.minimalIdentifier,
                        targetLanguage: translationController.targetLanguage?.minimalIdentifier,
                        for: article.id
                    )
                }
            } catch {
                translationController.recordError(error)
            }
        }
    }
}
#endif
