import AVFoundation
import CoreMedia
import Foundation
import Speech

/// Transcribes audio files with the system's SpeechAnalyzer models, which the system
/// downloads per language and shares between apps.
nonisolated struct SpeechTranscriptionEngine: Sendable {

    static var isSupportedOnDevice: Bool { SpeechTranscriber.isAvailable }

    func supportedLocale(for locale: Locale) async -> Locale? {
        // A bare language such as "en" otherwise resolves to an arbitrary region.
        let likelyLocale = locale.region == nil
            ? Locale(identifier: locale.language.maximalIdentifier)
            : locale
        if let exact = await SpeechTranscriber.supportedLocale(equivalentTo: likelyLocale) {
            return exact
        }
        guard let languageCode = locale.language.languageCode else { return nil }
        let sameLanguage = await SpeechTranscriber.supportedLocales.filter {
            $0.language.languageCode == languageCode
        }
        let preferredRegion = Locale.current.region
        return sameLanguage.first { $0.region == preferredRegion } ?? sameLanguage.first
    }

    func isModelInstalled(for locale: Locale) async -> Bool {
        guard let supported = await supportedLocale(for: locale) else { return false }
        let identifier = supported.identifier(.bcp47)
        return await SpeechTranscriber.installedLocales.contains { $0.identifier(.bcp47) == identifier }
    }

    func installModel(for locale: Locale, progress: (@Sendable (Double) -> Void)?) async throws {
        guard let supported = await supportedLocale(for: locale) else {
            throw TranscriptionError.unsupportedLanguage
        }
        let transcriber = makeTranscriber(locale: supported)
        do {
            try await install(modules: [transcriber], progress: progress)
        } catch {
            guard await releaseLeastNeededLocale(keeping: supported) else { throw error }
            try await install(modules: [transcriber], progress: progress)
        }
    }

    func releaseModels() async {
        for locale in await AssetInventory.reservedLocales {
            await AssetInventory.release(reservedLocale: locale)
        }
    }

    func transcribe(
        audioFileURL: URL,
        locale: Locale,
        progress: (@Sendable (Double) -> Void)?
    ) async throws -> [TranscriptSegment] {
        guard Self.isSupportedOnDevice else { throw TranscriptionError.notAvailable }
        guard let audioFile = try? AVAudioFile(forReading: audioFileURL) else {
            throw TranscriptionError.audioFileUnreadable
        }
        try await installModel(for: locale, progress: nil)
        guard let supported = await supportedLocale(for: locale) else {
            throw TranscriptionError.unsupportedLanguage
        }

        let totalSeconds = Double(audioFile.length) / audioFile.processingFormat.sampleRate
        let transcriber = makeTranscriber(locale: supported)
        let analyzer = SpeechAnalyzer(modules: [transcriber])

        let resultsTask = Task {
            var builder = TranscriptSegmentBuilder()
            for try await result in transcriber.results {
                Self.feed(result.text, into: &builder)
                if totalSeconds > 0 {
                    progress?(min(1, result.range.end.seconds / totalSeconds))
                }
            }
            builder.flush()
            return builder.segments
        }

        return try await withTaskCancellationHandler {
            do {
                if let lastSampleTime = try await analyzer.analyzeSequence(from: audioFile) {
                    try await analyzer.finalizeAndFinish(through: lastSampleTime)
                } else {
                    await analyzer.cancelAndFinishNow()
                }
                try Task.checkCancellation()
                return try await resultsTask.value
            } catch {
                resultsTask.cancel()
                throw error
            }
        } onCancel: {
            resultsTask.cancel()
            Task { await analyzer.cancelAndFinishNow() }
        }
    }

    private static func feed(_ text: AttributedString, into builder: inout TranscriptSegmentBuilder) {
        for run in text.runs {
            let timeRange = run[AttributeScopes.SpeechAttributes.TimeRangeAttribute.self]
            builder.consume(
                String(text[run.range].characters),
                start: timeRange?.start.seconds,
                end: timeRange?.end.seconds
            )
        }
    }

    private func makeTranscriber(locale: Locale) -> SpeechTranscriber {
        SpeechTranscriber(
            locale: locale,
            transcriptionOptions: [],
            reportingOptions: [],
            attributeOptions: [.audioTimeRange]
        )
    }

    private func install(modules: [any SpeechModule], progress: (@Sendable (Double) -> Void)?) async throws {
        guard let request = try await AssetInventory.assetInstallationRequest(supporting: modules) else {
            progress?(1)
            return
        }
        let observation = request.progress.observe(\.fractionCompleted) { reportedProgress, _ in
            progress?(reportedProgress.fractionCompleted)
        }
        defer { observation.invalidate() }
        try await request.downloadAndInstall()
    }

    /// The system only keeps a few languages reserved per app, so an older one makes way for a new one.
    private func releaseLeastNeededLocale(keeping locale: Locale) async -> Bool {
        let keptIdentifiers = [locale.identifier(.bcp47), Locale.current.identifier(.bcp47)]
        let reserved = await AssetInventory.reservedLocales
        let candidate = reserved.first { !keptIdentifiers.contains($0.identifier(.bcp47)) }
            ?? reserved.first { $0.identifier(.bcp47) != locale.identifier(.bcp47) }
        guard let candidate else { return false }
        return await AssetInventory.release(reservedLocale: candidate)
    }
}
