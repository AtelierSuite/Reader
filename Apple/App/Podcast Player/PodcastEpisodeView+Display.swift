import SwiftUI
import FoundationModels
import Hanami

extension PodcastEpisodeView {

    var isOffline: Bool {
        !networkMonitor.isOnline
    }

    var downloadProgress: DownloadProgress? {
        downloadManager.activeDownloads[article.id]
    }

    var transcriptionStatus: PodcastTranscriptionStatus? {
        transcriptionQueue.statuses[article.id]
    }

    var canCreateTranscript: Bool {
        isDownloaded && transcript == nil && PodcastTranscriber.isAvailable
            && !(transcriptionStatus?.isActive ?? false)
    }

    var canPlay: Bool {
        isDownloaded || !isOffline
    }

    var canDownload: Bool {
        !isDownloaded && !isOffline && downloadProgress == nil
    }

    var isAppleIntelligenceAvailable: Bool {
        AppleIntelligenceAvailability.isAvailable
    }

    var hasTranslationForCurrentMode: Bool {
        if showingSummary {
            return translatedSummary != nil
        }
        return translatedText != nil
    }

    var displayText: String? {
        guard let summary = article.summary, !summary.isEmpty else { return nil }
        if showingSummary, let summarizedText {
            if showingTranslation, let translatedSummary {
                return translatedSummary
            }
            return summarizedText
        }
        if showingTranslation, let translatedText {
            return translatedText
        }
        return summary
    }

    var episodeNotes: some View {
        VStack(alignment: .leading, spacing: 8) {
            #if !os(visionOS)
            if translationController.shouldShowBanner(
                isTranslating: isTranslating,
                showingTranslation: showingTranslation
            ) {
                TranslationBannerView(
                    controller: translationController,
                    isTranslating: isTranslating,
                    onSelectSource: { selectTranslationSourceLanguage($0) },
                    onSelectTarget: { selectTranslationTargetLanguage($0) },
                    onRetry: { triggerTranslation() },
                    onShowOriginal: { dismissTranslation() }
                )
                .transition(.blurReplace)
            }
            #endif
            if showingSummary && summarizedText != nil {
                Text(
                    String(
                        localized: "AppleIntelligence.VerifyImportantInformation",
                        table: "Settings"
                    )
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            if let text = displayText {
                ContentBlockStack(
                    text: text,
                    imageNamespace: imageViewerNamespace,
                    onImageTap: { url in imageViewerURL = url }
                )
                .id("\(showingSummary)-\(showingTranslation)")
                .transition(.blurReplace)
            }
        }
    }

    var isThisEpisode: Bool {
        audioPlayer.currentArticleID == article.id
    }

    func initializeEpisode() async {
        feedManager.markRead(article)
        if let feed = feedManager.feed(forArticle: article) {
            feedName = feed.title
            if let data = feed.acronymIcon {
                acronymIcon = UIImage(data: data)
            }
            icon = await Iconography.shared.icon(for: feed)
        }
        if let cached = try? DatabaseManager.shared.cachedArticleSummary(for: article.id),
           !cached.isEmpty {
            hasCachedSummary = true
        }
        if let cached = try? DatabaseManager.shared.cachedArticleTranslation(for: article.id),
           let text = cached.text, !text.isEmpty {
            translatedText = text
            #if !os(visionOS)
            translationController.applyCachedLanguages(
                sourceIdentifier: cached.sourceLanguage,
                targetIdentifier: cached.targetLanguage
            )
            #endif
        }
        isDownloaded = downloadManager.isDownloaded(articleID: article.id)
        await refreshTranscript()
    }

    /// Shows the stored transcript, fetching the publisher's when the episode has none.
    func refreshTranscript() async {
        loadTranscript()
        guard transcript == nil else { return }
        if await PublisherTranscriptLoader.shared.loadIfNeeded(articleID: article.id) {
            loadTranscript()
        }
    }

    func loadTranscript() {
        let cached = try? DatabaseManager.shared.cachedTranscript(for: article.id)
        transcript = (cached?.isEmpty ?? true) ? nil : cached
        if transcript == nil {
            showingTranscript = false
        }
    }
}
