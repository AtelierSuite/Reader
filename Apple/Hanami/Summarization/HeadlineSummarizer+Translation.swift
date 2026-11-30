import Foundation
import FoundationModels
import NaturalLanguage

extension HeadlineSummarizer {

    // MARK: - Headline Translation

    /// Detects each headline's language and runs a translation pass on
    /// anything that isn't in the app's display language. The model
    /// frequently ignores in-prompt language directives when the source
    /// articles are in a different language, so this is a deterministic
    /// safety net.
    static func translateHeadlinesIfNeeded(
        _ events: [ResolvedEvent]
    ) async -> [ResolvedEvent] {
        let target = displayLanguage
        var translatedEvents: [ResolvedEvent] = []
        translatedEvents.reserveCapacity(events.count)
        for event in events {
            guard !Task.isCancelled,
                  let detected = detectLanguage(of: event.headline),
                  !languagesMatch(detected, target) else {
                translatedEvents.append(event)
                continue
            }
            log(
                logModule,
                "translating headline (detected=\(detected.minimalIdentifier) -> \(target.minimalIdentifier)): \(event.headline)"
            )
            if let translated = await translate(headline: event.headline, into: target),
               !translated.isEmpty {
                translatedEvents.append(ResolvedEvent(
                    headline: translated,
                    articleIDs: event.articleIDs,
                    isMajorWorldEvent: event.isMajorWorldEvent
                ))
            } else {
                translatedEvents.append(event)
            }
        }
        return translatedEvents
    }

    /// The language the app is actually running in (the user's per-app
    /// language when set, otherwise the best match between the device
    /// languages and the app's localizations). This matches the language
    /// of the localized prompt, so detection and instructions agree.
    nonisolated static var displayLanguage: Locale.Language {
        if let preferred = Bundle.main.preferredLocalizations.first,
           preferred != "Base" {
            return Locale.Language(identifier: preferred)
        }
        return Locale.current.language
    }

    /// Compares language code plus script instead of raw identifiers, so
    /// `zh-Hans` matches a `zh` target (Locale.Language infers likely
    /// subtags) and regional variants like `en` vs `en-GB` match, while
    /// `zh-Hans` vs `zh-Hant` still counts as a mismatch and gets
    /// converted.
    nonisolated static func languagesMatch(
        _ first: Locale.Language,
        _ second: Locale.Language
    ) -> Bool {
        guard let firstCode = first.languageCode,
              let secondCode = second.languageCode else { return false }
        guard firstCode == secondCode else { return false }
        guard let firstScript = first.script,
              let secondScript = second.script else { return true }
        return firstScript == secondScript
    }

    nonisolated private static func detectLanguage(of text: String) -> Locale.Language? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let dominant = recognizer.dominantLanguage else { return nil }
        return Locale.Language(identifier: dominant.rawValue)
    }

    private static func translate(
        headline: String,
        into target: Locale.Language
    ) async -> String? {
        let langName = Locale(identifier: "en")
            .localizedString(forIdentifier: target.minimalIdentifier) ?? "English"
        let instructions = "Translate the user's text into \(langName). "
            + "Output only the translated text. Keep proper nouns. Do not add commentary."
        do {
            return try await withLanguageModelSessionGate {
                let session = LanguageModelSession(instructions: instructions)
                let response = try await session.respond(to: headline)
                return response.content.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        } catch {
            log(logModule, "translation failed: \(error.localizedDescription)")
            return nil
        }
    }
}
