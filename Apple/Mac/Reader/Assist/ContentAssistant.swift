import FoundationModels
import Hanami
import Observation
import SwiftUI
@preconcurrency import Translation

/// Summaries and translations for one piece of content, as the iOS viewers
/// offer them: cached in the database, a summary can itself be translated,
/// and either can be put back to the original.
@MainActor
@Observable
final class ContentAssistant {

    let article: Article
    let translatesTitle: Bool

    private(set) var summary: String?
    private(set) var translatedTitle: String?
    private(set) var translatedText: String?
    private(set) var translatedSummary: String?
    private(set) var isSummarizing = false
    private(set) var isTranslating = false
    private(set) var hasCachedSummary = false
    var showingSummary = false
    var showingTranslation = false
    var summaryError: String?
    var translationError: String?
    var translationConfiguration: TranslationSession.Configuration?
    private(set) var sourceLanguage: Locale.Language?
    private(set) var targetLanguage: Locale.Language?
    private(set) var supportedLanguages: [Locale.Language] = []
    private(set) var isTranslationBannerPresented = false

    var showsTranslationBanner: Bool {
        isTranslationBannerPresented || showingTranslation || isTranslating || translationError != nil
    }

    init(article: Article, translatesTitle: Bool) {
        self.article = article
        self.translatesTitle = translatesTitle
    }

    var isWorking: Bool { isSummarizing || isTranslating }
    var canSummarize: Bool { AppleIntelligenceAvailability.isAvailable }

    var hasTranslationForCurrentMode: Bool {
        showingSummary ? translatedSummary != nil : translatedText != nil
    }

    func displayTitle(original: String) -> String {
        guard showingTranslation, !showingSummary, let translatedTitle, !translatedTitle.isEmpty else {
            return original
        }
        return translatedTitle
    }

    func displayText(original: String?) -> String? {
        if showingSummary, let summary {
            return showingTranslation ? translatedSummary ?? summary : summary
        }
        if showingTranslation, let translatedText {
            return translatedText
        }
        return original
    }

    func loadCached() async {
        guard !article.isEphemeral else { return }
        let articleID = article.id
        let (translation, cachedSummary) = await Task.detached(priority: .userInitiated) {
            (
                try? DatabaseManager.shared.cachedArticleTranslation(for: articleID),
                try? DatabaseManager.shared.cachedArticleSummary(for: articleID)
            )
        }.value
        if let translation {
            translatedTitle = translation.title
            translatedText = translation.text
            translatedSummary = translation.summary
            showingTranslation = translation.title != nil || translation.text != nil
            applyCachedLanguages(
                sourceIdentifier: translation.sourceLanguage,
                targetIdentifier: translation.targetLanguage
            )
        }
        hasCachedSummary = !(cachedSummary ?? "").isEmpty
    }

    func toggleSummary(source: String?) {
        if summary != nil {
            withAnimation(.smooth.speed(2.0)) { showingSummary.toggle() }
            return
        }
        guard !isSummarizing else { return }
        Task {
            await summarize(source: source)
            if summary != nil {
                withAnimation(.smooth.speed(2.0)) { showingSummary = true }
            }
        }
    }

    func toggleTranslation(source: String?) {
        if hasTranslationForCurrentMode && !isTranslating {
            withAnimation(.smooth.speed(2.0)) {
                showingTranslation.toggle()
                isTranslationBannerPresented = showingTranslation
                if !showingTranslation {
                    translationError = nil
                }
            }
        } else if !isTranslating {
            isTranslationBannerPresented = true
            Task {
                await prepareAndTriggerTranslation(source: source)
            }
        }
    }

    func selectSourceLanguage(_ language: Locale.Language, source: String?) {
        guard !isTranslating else { return }
        isTranslationBannerPresented = true
        Task {
            await prepareAndTriggerTranslation(source: source, overrideSource: language)
        }
    }

    func selectTargetLanguage(_ language: Locale.Language, source: String?) {
        guard !isTranslating else { return }
        isTranslationBannerPresented = true
        Task {
            await prepareAndTriggerTranslation(source: source, overrideTarget: language)
        }
    }

    func retryTranslation(source: String?) {
        guard !isTranslating else { return }
        isTranslationBannerPresented = true
        Task {
            await prepareAndTriggerTranslation(source: source)
        }
    }

    func loadSupportedLanguagesIfNeeded() async {
        guard supportedLanguages.isEmpty else { return }
        let languages = await TranslationLanguageResolver.supportedLanguages()
        supportedLanguages = languages
        if let existingSource = sourceLanguage {
            sourceLanguage = TranslationLanguageResolver.resolveLanguage(existingSource, in: languages) ?? existingSource
        }
        if let existingTarget = targetLanguage {
            targetLanguage = TranslationLanguageResolver.resolveLanguage(existingTarget, in: languages) ?? existingTarget
        }
    }

    func showOriginal() {
        withAnimation(.smooth.speed(2.0)) {
            showingSummary = false
            showingTranslation = false
            isTranslationBannerPresented = false
            translationError = nil
        }
    }

    func translate(with session: TranslationSession, source: String?) async {
        isTranslating = true
        defer { isTranslating = false }
        do {
            if showingSummary, let summary, !summary.isEmpty {
                let response = try await session.translate(summary)
                translatedSummary = response.targetText
                recordCompletedLanguages(
                    source: response.sourceLanguage,
                    target: response.targetLanguage
                )
                if !article.isEphemeral {
                    try? DatabaseManager.shared.cacheTranslatedSummary(
                        response.targetText,
                        sourceLanguage: sourceLanguage?.minimalIdentifier,
                        targetLanguage: targetLanguage?.minimalIdentifier,
                        for: article.id
                    )
                }
            } else {
                let source = source ?? ""
                guard !ContentBlock.plainText(from: source).isEmpty else { return }
                let result = try await ContentBlock.translateArticleContent(
                    title: translatesTitle ? article.title : nil, markerText: source, session: session
                )
                translatedTitle = result.title
                translatedText = result.text
                recordCompletedLanguages(
                    source: result.sourceLanguage,
                    target: result.targetLanguage
                )
                if !article.isEphemeral {
                    try? DatabaseManager.shared.cacheArticleTranslation(
                        title: result.title,
                        text: result.text,
                        sourceLanguage: sourceLanguage?.minimalIdentifier,
                        targetLanguage: targetLanguage?.minimalIdentifier,
                        for: article.id
                    )
                }
            }
            withAnimation(.smooth.speed(2.0)) { showingTranslation = true }
        } catch {
            log("Translation", "failed: \(error)")
            let reason = TranslationLanguageResolver.failureReason(for: error)
            if reason == .unableToIdentifyLanguage {
                sourceLanguage = nil
                translationError = nil
                isTranslationBannerPresented = true
            } else {
                translationError = reason.localizedMessage
            }
        }
    }

    private func applyCachedLanguages(sourceIdentifier: String?, targetIdentifier: String?) {
        if let sourceIdentifier, !sourceIdentifier.isEmpty {
            let language = Locale.Language(identifier: sourceIdentifier)
            sourceLanguage = supportedLanguages.isEmpty
                ? language
                : (TranslationLanguageResolver.resolveLanguage(language, in: supportedLanguages) ?? language)
        }
        if let targetIdentifier, !targetIdentifier.isEmpty {
            let language = Locale.Language(identifier: targetIdentifier)
            targetLanguage = supportedLanguages.isEmpty
                ? language
                : (TranslationLanguageResolver.resolveLanguage(language, in: supportedLanguages) ?? language)
        }
    }

    private func recordCompletedLanguages(source: Locale.Language?, target: Locale.Language?) {
        translationError = nil
        if let source {
            sourceLanguage = TranslationLanguageResolver.resolveLanguage(source, in: supportedLanguages) ?? source
        }
        if let target {
            targetLanguage = TranslationLanguageResolver.resolveLanguage(target, in: supportedLanguages) ?? target
        }
    }

    private func prepareAndTriggerTranslation(
        source: String?,
        overrideSource: Locale.Language? = nil,
        overrideTarget: Locale.Language? = nil
    ) async {
        isTranslationBannerPresented = true
        translationError = nil
        await loadSupportedLanguagesIfNeeded()

        let sampleText: String
        if showingSummary, let summary, !summary.isEmpty {
            sampleText = summary
        } else {
            let bodySource = source ?? ""
            sampleText = translatesTitle ? "\(article.title)\n\(bodySource)" : bodySource
        }

        let resolvedSource: Locale.Language?
        if let overrideSource {
            resolvedSource = TranslationLanguageResolver.resolveLanguage(overrideSource, in: supportedLanguages) ?? overrideSource
        } else if let existingSource = sourceLanguage {
            resolvedSource = TranslationLanguageResolver.resolveLanguage(existingSource, in: supportedLanguages) ?? existingSource
        } else if let detected = TranslationLanguageResolver.detectLanguage(in: sampleText) {
            resolvedSource = TranslationLanguageResolver.resolveLanguage(detected, in: supportedLanguages) ?? detected
        } else {
            resolvedSource = nil
        }

        let resolvedTarget: Locale.Language?
        if let overrideTarget {
            resolvedTarget = TranslationLanguageResolver.resolveLanguage(overrideTarget, in: supportedLanguages) ?? overrideTarget
        } else if let existingTarget = targetLanguage {
            resolvedTarget = TranslationLanguageResolver.resolveLanguage(existingTarget, in: supportedLanguages) ?? existingTarget
        } else {
            resolvedTarget = TranslationLanguageResolver.defaultTargetLanguage(
                forSource: resolvedSource,
                supported: supportedLanguages
            )
        }

        sourceLanguage = resolvedSource
        targetLanguage = resolvedTarget

        guard let resolvedSource, let resolvedTarget else {
            return
        }

        if TranslationLanguageResolver.languagesMatch(resolvedSource, resolvedTarget) {
            translationError = TranslationFailureReason.sameSourceAndTarget.localizedMessage
            return
        }
        let pairSupported = await TranslationLanguageResolver.isPairSupported(
            from: resolvedSource,
            to: resolvedTarget
        )
        if !pairSupported {
            translationError = TranslationFailureReason.unsupportedLanguagePairing.localizedMessage
            return
        }

        if translationConfiguration == nil
            || translationConfiguration?.source != resolvedSource
            || translationConfiguration?.target != resolvedTarget {
            translationConfiguration = TranslationSession.Configuration(
                source: resolvedSource,
                target: resolvedTarget
            )
        } else {
            translationConfiguration?.invalidate()
        }
    }

    private func summarize(source: String?) async {
        if !article.isEphemeral,
           let cached = try? DatabaseManager.shared.cachedArticleSummary(for: article.id), !cached.isEmpty {
            summary = cached
            return
        }
        let plainSource = ContentBlock.plainText(from: source ?? "")
        guard !plainSource.isEmpty else { return }
        isSummarizing = true
        defer { isSummarizing = false }
        do {
            let instructions = String(localized: "Article.Summarize.Prompt", table: "Articles")
            let session = LanguageModelSession(instructions: instructions)
            let response = try await session.respond(to: plainSource)
            summary = response.content
            hasCachedSummary = true
            if !article.isEphemeral {
                try? DatabaseManager.shared.cacheArticleSummary(response.content, for: article.id)
            }
        } catch {
            summaryError = error.localizedDescription
        }
    }
}
