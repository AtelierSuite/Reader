import Foundation
import Hanami

extension TranslationFailureReason {

    nonisolated var localizedMessage: String {
        switch self {
        case .unableToIdentifyLanguage:
            return String(localized: "Article.Translation.Error.UnableToIdentify", table: "Articles")
        case .unsupportedLanguagePairing:
            return String(localized: "Article.Translation.Error.UnsupportedPairing", table: "Articles")
        case .sameSourceAndTarget:
            return String(localized: "Article.Translation.Error.SameLanguage", table: "Articles")
        case .cancelled:
            return String(localized: "Article.Translation.Error.Cancelled", table: "Articles")
        case .unknown(let description):
            return description
        }
    }
}
