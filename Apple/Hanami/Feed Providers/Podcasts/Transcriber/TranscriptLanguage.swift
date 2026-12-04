import Foundation
import NaturalLanguage

nonisolated enum TranscriptLanguage {

    static let minimumConfidence = 0.6

    /// The language an episode is most likely spoken in, falling back to the device's.
    static func locale(for sample: String) -> Locale {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(String(sample.prefix(2000)))
        guard let language = recognizer.dominantLanguage,
              let confidence = recognizer.languageHypotheses(withMaximum: 1)[language],
              confidence >= minimumConfidence else {
            return .current
        }
        if Locale.current.language.languageCode?.identifier == Locale(identifier: language.rawValue)
            .language.languageCode?.identifier {
            return .current
        }
        return Locale(identifier: language.rawValue)
    }
}
