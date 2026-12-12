import Foundation
import NaturalLanguage
#if !os(visionOS)
@preconcurrency import Translation
#endif

public enum TranslationFailureReason: Sendable, Equatable {
    case unableToIdentifyLanguage
    case unsupportedLanguagePairing
    case sameSourceAndTarget
    case cancelled
    case unknown(String)
}

public enum TranslationLanguageResolver {

    public nonisolated static func detectLanguage(in text: String) -> Locale.Language? {
        let plainText = ContentBlock.plainText(from: text)
        let sampleSource = plainText.isEmpty ? text : plainText
        let trimmed = sampleSource.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let sample = String(trimmed.prefix(2000))
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(sample)
        guard let dominant = recognizer.dominantLanguage,
              dominant != .undetermined else {
            return nil
        }
        return Locale.Language(identifier: dominant.rawValue)
    }

    public nonisolated static func languagesMatch(
        _ first: Locale.Language,
        _ second: Locale.Language
    ) -> Bool {
        guard let firstCode = first.languageCode,
              let secondCode = second.languageCode else {
            return first.minimalIdentifier == second.minimalIdentifier
        }
        guard firstCode == secondCode else { return false }
        guard let firstScript = first.script,
              let secondScript = second.script else {
            return true
        }
        return firstScript == secondScript
    }

    public nonisolated static func displayName(for language: Locale.Language) -> String {
        let identifier = language.minimalIdentifier
        return Locale.current.localizedString(forIdentifier: identifier) ?? identifier
    }

    public nonisolated static func resolveLanguage(
        _ candidate: Locale.Language,
        in supported: [Locale.Language]
    ) -> Locale.Language? {
        if let exact = supported.first(where: { $0.minimalIdentifier == candidate.minimalIdentifier }) {
            return exact
        }
        if let regionMatch = supported.first(where: {
            $0.languageCode == candidate.languageCode
                && $0.script == candidate.script
                && $0.region == candidate.region
        }) {
            return regionMatch
        }
        if let scriptMatch = supported.first(where: { languagesMatch($0, candidate) }) {
            return scriptMatch
        }
        return supported.first(where: { $0.languageCode == candidate.languageCode })
    }

    public nonisolated static func defaultTargetLanguage(
        forSource source: Locale.Language?,
        supported: [Locale.Language]
    ) -> Locale.Language? {
        var firstResolved: Locale.Language?
        for identifier in Locale.preferredLanguages {
            let preferred = Locale.Language(identifier: identifier)
            guard let resolved = resolveLanguage(preferred, in: supported) else { continue }
            if firstResolved == nil {
                firstResolved = resolved
            }
            if let source, languagesMatch(source, resolved) {
                continue
            }
            return resolved
        }
        if let source, !languagesMatch(source, Locale.Language(identifier: "en")),
           let english = resolveLanguage(Locale.Language(identifier: "en"), in: supported) {
            return english
        }
        return firstResolved ?? supported.first
    }

    #if !os(visionOS)
    public static func supportedLanguages() async -> [Locale.Language] {
        let availability = LanguageAvailability()
        let rawLanguages = await availability.supportedLanguages
        var seenIdentifiers = Set<String>()
        var uniqueLanguages: [Locale.Language] = []
        for language in rawLanguages {
            let identifier = language.minimalIdentifier
            if seenIdentifiers.insert(identifier).inserted {
                uniqueLanguages.append(language)
            }
        }
        return uniqueLanguages.sorted {
            displayName(for: $0).localizedCaseInsensitiveCompare(displayName(for: $1)) == .orderedAscending
        }
    }

    public static func isPairSupported(
        from source: Locale.Language,
        to target: Locale.Language
    ) async -> Bool {
        let availability = LanguageAvailability()
        let status = await availability.status(from: source, to: target)
        return status != .unsupported
    }

    public nonisolated static func failureReason(for error: Error) -> TranslationFailureReason {
        switch error {
        case is CancellationError, TranslationError.alreadyCancelled:
            return .cancelled
        case TranslationError.unableToIdentifyLanguage:
            return .unableToIdentifyLanguage
        case TranslationError.unsupportedSourceLanguage,
             TranslationError.unsupportedTargetLanguage,
             TranslationError.unsupportedLanguagePairing:
            return .unsupportedLanguagePairing
        default:
            return .unknown(error.localizedDescription)
        }
    }
    #endif
}
