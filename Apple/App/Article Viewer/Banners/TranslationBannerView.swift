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
    @State private var showingErrorAlert = false

    private var hasError: Bool {
        controller.errorMessage != nil && !isTranslating
    }

    private var glassTint: Color {
        .cyan.opacity(colorScheme == .dark ? 0.35 : 0.85)
    }

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                if isTranslating {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.white)
                } else if hasError {
                    Button {
                        showingErrorAlert = true
                    } label: {
                        Image(systemName: "translate")
                            .font(.subheadline.weight(.medium))
                    }
                    .buttonStyle(.plain)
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
            }
            .padding(.leading, 14)
            .padding(.trailing, 8)
            .padding(.vertical, 6)
            .compatibleGlassEffect(
                in: .capsule,
                tint: glassTint,
                interactive: true
            )

            Button(action: onShowOriginal) {
                Image(systemName: "xmark")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .compatibleGlassEffect(
                in: .circle,
                tint: glassTint,
                interactive: true
            )
            .accessibilityLabel(String(localized: "Article.ShowOriginal", table: "Articles"))
        }
        .foregroundStyle(.white)
        .onChange(of: controller.errorMessage) { _, newValue in
            if newValue != nil {
                showingErrorAlert = true
            }
        }
        .alert(
            String(localized: "Article.Translate", table: "Articles"),
            isPresented: $showingErrorAlert
        ) {
            Button(String(localized: "Article.Translation.Retry", table: "Articles"), action: onRetry)
            Button(String(localized: "Shared.OK"), role: .cancel) {}
        } message: {
            Text(controller.errorMessage ?? "")
        }
        .task {
            await controller.loadSupportedLanguagesIfNeeded()
        }
    }

    private var sourceDisplayName: String {
        if let sourceLanguage = controller.sourceLanguage {
            return TranslationLanguageResolver.displayName(for: sourceLanguage)
        }
        return String(localized: "Article.Translation.SourceLanguage", table: "Articles")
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
        let isSelected = selectedLanguage != nil
        return Menu {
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
                    .font(.subheadline.weight(isSelected ? .medium : .regular))
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.75))
            }
            .foregroundStyle(.white.opacity(isSelected ? 1.0 : 0.72))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .frame(minHeight: 34)
            .background(.white.opacity(isSelected ? 0.18 : 0.10), in: .capsule)
            .contentShape(.capsule)
        }
        .disabled(isTranslating || controller.supportedLanguages.isEmpty)
        .accessibilityLabel(accessibilityLabel)
    }
}
#endif
