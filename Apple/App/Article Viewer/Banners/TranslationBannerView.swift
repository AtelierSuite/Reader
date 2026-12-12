#if !os(visionOS)
import Hanami
import SwiftUI

struct TranslationBannerView: View {

    let controller: TranslationBannerController
    let isTranslating: Bool
    let onSelectSource: (Locale.Language) -> Void
    let onSelectTarget: (Locale.Language) -> Void
    let onRetry: () -> Void
    let onShowOriginal: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    private var hasError: Bool {
        controller.errorMessage != nil && !isTranslating
    }

    private var glassTint: Color {
        .cyan.opacity(colorScheme == .dark ? 0.35 : 0.85)
    }

    var body: some View {
        Group {
            if hasError {
                bannerContent
                    .compatibleGlassEffect(
                        in: .rect(cornerRadius: 24),
                        tint: glassTint,
                        interactive: true
                    )
            } else {
                bannerContent
                    .compatibleGlassEffect(
                        in: .capsule,
                        tint: glassTint,
                        interactive: true
                    )
            }
        }
        .foregroundStyle(.white)
        .task {
            await controller.loadSupportedLanguagesIfNeeded()
        }
    }

    private var bannerContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if isTranslating {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.white)
                } else {
                    Image(systemName: "translate")
                        .font(.subheadline.weight(.medium))
                }

                languageMenu(
                    title: sourceDisplayName,
                    accessibilityLabel: String(localized: "Article.Translation.SourceLanguage", table: "Articles"),
                    selectedLanguage: controller.sourceLanguage,
                    onSelect: onSelectSource
                )

                Image(systemName: "arrow.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.75))

                languageMenu(
                    title: targetDisplayName,
                    accessibilityLabel: String(localized: "Article.Translation.TargetLanguage", table: "Articles"),
                    selectedLanguage: controller.targetLanguage,
                    onSelect: onSelectTarget
                )

                if hasError {
                    Spacer(minLength: 4)
                }

                Button(action: onShowOriginal) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.85))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(localized: "Article.ShowOriginal", table: "Articles"))
            }

            if let errorMessage = controller.errorMessage, !isTranslating {
                HStack(alignment: .center, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.9))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Button(String(localized: "Article.Translation.Retry", table: "Articles"), action: onRetry)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .buttonStyle(.plain)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(.white.opacity(0.2), in: .capsule)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var sourceDisplayName: String {
        if let sourceLanguage = controller.sourceLanguage {
            return TranslationLanguageResolver.displayName(for: sourceLanguage)
        }
        return String(localized: "Article.Translation.AutoDetect", table: "Articles")
    }

    private var targetDisplayName: String {
        if let targetLanguage = controller.targetLanguage {
            return TranslationLanguageResolver.displayName(for: targetLanguage)
        }
        return String(localized: "Article.Translation.TargetLanguage", table: "Articles")
    }

    private func languageMenu(
        title: String,
        accessibilityLabel: String,
        selectedLanguage: Locale.Language?,
        onSelect: @escaping (Locale.Language) -> Void
    ) -> some View {
        Menu {
            ForEach(controller.supportedLanguages, id: \.minimalIdentifier) { language in
                Button {
                    onSelect(language)
                } label: {
                    if let selectedLanguage,
                       TranslationLanguageResolver.languagesMatch(selectedLanguage, language) {
                        Label(TranslationLanguageResolver.displayName(for: language), systemImage: "checkmark")
                    } else {
                        Text(TranslationLanguageResolver.displayName(for: language))
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.75))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(.white.opacity(0.18), in: .capsule)
        }
        .disabled(isTranslating || controller.supportedLanguages.isEmpty)
        .accessibilityLabel(accessibilityLabel)
    }
}
#endif
