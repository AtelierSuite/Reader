#if !os(visionOS)
import Foundation
import Hanami
import Observation
@preconcurrency import Translation

@MainActor
@Observable
final class TranslationBannerController {

    var configuration: TranslationSession.Configuration?
    var sourceLanguage: Locale.Language?
    var targetLanguage: Locale.Language?
    var supportedLanguages: [Locale.Language] = []
    var errorMessage: String?
    var isPresented = false

    func shouldShowBanner(isTranslating: Bool, showingTranslation: Bool) -> Bool {
        isPresented || showingTranslation || isTranslating || errorMessage != nil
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

    func applyCachedLanguages(sourceIdentifier: String?, targetIdentifier: String?) {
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

    func prepareAndTrigger(
        sampleText: String,
        overrideSource: Locale.Language? = nil,
        overrideTarget: Locale.Language? = nil
    ) async {
        isPresented = true
        errorMessage = nil
        await loadSupportedLanguagesIfNeeded()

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
            errorMessage = TranslationFailureReason.sameSourceAndTarget.localizedMessage
            return
        }
        let pairSupported = await TranslationLanguageResolver.isPairSupported(
            from: resolvedSource,
            to: resolvedTarget
        )
        if !pairSupported {
            errorMessage = TranslationFailureReason.unsupportedLanguagePairing.localizedMessage
            return
        }

        if configuration == nil
            || configuration?.source != resolvedSource
            || configuration?.target != resolvedTarget {
            configuration = TranslationSession.Configuration(
                source: resolvedSource,
                target: resolvedTarget
            )
        } else {
            configuration?.invalidate()
        }
    }

    func recordCompletedLanguages(source: Locale.Language?, target: Locale.Language?) {
        errorMessage = nil
        if let source {
            sourceLanguage = TranslationLanguageResolver.resolveLanguage(source, in: supportedLanguages) ?? source
        }
        if let target {
            targetLanguage = TranslationLanguageResolver.resolveLanguage(target, in: supportedLanguages) ?? target
        }
    }

    func recordError(_ error: Error) {
        log("Translation", "failed: \(error)")
        let reason = TranslationLanguageResolver.failureReason(for: error)
        if reason == .unableToIdentifyLanguage {
            sourceLanguage = nil
            errorMessage = nil
            isPresented = true
            return
        }
        errorMessage = reason.localizedMessage
    }

    func dismiss() {
        isPresented = false
        errorMessage = nil
    }

    func reset() {
        isPresented = false
        sourceLanguage = nil
        targetLanguage = nil
        errorMessage = nil
        configuration = nil
    }
}
#endif
