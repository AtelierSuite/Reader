import Hanami
import SwiftUI

struct ContentTranslationBanner: View {

    @Bindable var assistant: ContentAssistant
    let source: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "translate")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                languageMenu(
                    title: sourceDisplayName,
                    accessibilityLabel: text("Article.Translation.SourceLanguage"),
                    selectedLanguage: assistant.sourceLanguage
                ) { language in
                    assistant.selectSourceLanguage(language, source: source)
                }

                Image(systemName: "arrow.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)

                languageMenu(
                    title: targetDisplayName,
                    accessibilityLabel: text("Article.Translation.TargetLanguage"),
                    selectedLanguage: assistant.targetLanguage
                ) { language in
                    assistant.selectTargetLanguage(language, source: source)
                }

                Spacer(minLength: 4)
            }

            if let errorMessage = assistant.translationError, !assistant.isTranslating {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    Button(text("Article.Translation.Retry")) {
                        assistant.retryTranslation(source: source)
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.secondary.opacity(0.08), in: .rect(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(.primary.opacity(0.08), lineWidth: 0.5)
        )
        .task {
            await assistant.loadSupportedLanguagesIfNeeded()
        }
    }

    private var sourceDisplayName: String {
        if let sourceLanguage = assistant.sourceLanguage {
            return TranslationLanguageResolver.displayName(for: sourceLanguage)
        }
        return text("Article.Translation.SourceLanguage")
    }

    private var targetDisplayName: String {
        if let targetLanguage = assistant.targetLanguage {
            return TranslationLanguageResolver.displayName(for: targetLanguage)
        }
        return text("Article.Translation.TargetLanguage")
    }

    private func languageMenu(
        title: String,
        accessibilityLabel: String,
        selectedLanguage: Locale.Language?,
        onSelect: @escaping (Locale.Language) -> Void
    ) -> some View {
        Menu {
            ForEach(assistant.supportedLanguages, id: \.minimalIdentifier) { language in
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
            Text(title)
                .lineLimit(1)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .disabled(assistant.isTranslating || assistant.supportedLanguages.isEmpty)
        .accessibilityLabel(accessibilityLabel)
    }

    private func text(_ key: String) -> String {
        String(localized: String.LocalizationValue(key), table: "Articles")
    }
}
