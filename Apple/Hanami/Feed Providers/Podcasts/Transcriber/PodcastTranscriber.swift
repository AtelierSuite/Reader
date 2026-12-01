import Foundation

/// Gates on-device transcription on the user's opt-in and on what the device supports.
public nonisolated enum PodcastTranscriber {

    public static let enabledKey = "Podcast.TranscriptionEnabled"

    public static var isSupportedOnDevice: Bool {
        SpeechTranscriptionEngine.isSupportedOnDevice
    }

    public static var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: enabledKey)
    }

    public static var isAvailable: Bool {
        isEnabled && isSupportedOnDevice
    }

    /// `languageSample` is text in the episode's language, such as its title and notes.
    public static func transcribe(
        audioFileURL: URL,
        languageSample: String,
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> [TranscriptSegment] {
        guard isAvailable else {
            throw TranscriptionError.notAvailable
        }
        return try await SpeechTranscriptionEngine().transcribe(
            audioFileURL: audioFileURL,
            locale: TranscriptLanguage.locale(for: languageSample),
            progress: progress
        )
    }

    /// Fetches the model for the device's language up front, so the first transcript needs no wait.
    public static func installModelForCurrentLanguage(
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws {
        let engine = SpeechTranscriptionEngine()
        guard await engine.supportedLocale(for: .current) != nil else { return }
        try await engine.installModel(for: .current, progress: progress)
    }

    public static func releaseModels() async {
        await SpeechTranscriptionEngine().releaseModels()
    }

    /// Earlier versions kept their own speech model, which nothing uses any more.
    public static func removeLegacyModel() {
        guard let applicationSupport = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first else { return }
        try? FileManager.default.removeItem(at: applicationSupport.appendingPathComponent("FluidAudio"))
    }
}
