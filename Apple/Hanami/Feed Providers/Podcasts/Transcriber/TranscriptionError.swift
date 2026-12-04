import Foundation

public nonisolated enum TranscriptionError: Error {
    case notAvailable
    case audioFileUnreadable
    case unsupportedLanguage
}
