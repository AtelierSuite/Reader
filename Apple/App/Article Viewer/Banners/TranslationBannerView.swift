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

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if isTranslating {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "translate")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                languageMenu(
                    title: sourceDisplayName,
                    accessibilityLabel: String(localized: "Article.Translation.SourceLanguage", table: "Articles"),
                    selectedLanguage: controller.sourceLanguage,
                    onSelect: onSelectSource
                )

                Image(systemName: "arrow.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)

                languageMenu(
                    title: targetDisplayName,
                    accessibilityLabel: String(localized: "Article.Translation.TargetLanguage", table: "Articles"),
                    selectedLanguage: controller.targetLanguage,
                    onSelect: onSelectTarget
                )

                Spacer(minLength: 4)

                Button(action: onShowOriginal) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(localized: "Article.ShowOriginal", table: "Articles"))
            }

            if let errorMessage = controller.errorMessage, !isTranslating {
                HStack(alignment: .center, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Button(String(localized: "Article.Translation.Retry", table: "Articles"), action: onRetry)
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.borderless)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(.secondary.opacity(0.1), in: .rect(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(.primary.opacity(0.08), lineWidth: 0.5)
        )
        .task {
            await controller.loadSupportedLanguagesIfNeeded()
        }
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
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.primary.opacity(0.06), in: .capsule)
        }
        .disabled(isTranslating || controller.supportedLanguages.isEmpty)
        .accessibilityLabel(accessibilityLabel)
    }
}
#endif
