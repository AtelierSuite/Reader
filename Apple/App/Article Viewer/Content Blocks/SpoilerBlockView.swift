import SwiftUI
import Hanami

struct SpoilerBlockView: View {

    let label: String
    let content: String
    var textStyle: ContentBlockStack.TextStyle = .primary
    var font: UIFont = .preferredFont(forTextStyle: .body)
    let imageNamespace: Namespace.ID
    let onImageTap: (URL) -> Void
    var onLinkTap: ((URL) -> Void)?

    @State private var isRevealed = false

    private var displayLabel: String {
        label.isEmpty ? String(localized: "Spoiler.DefaultLabel", table: "Articles") : label
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(.smooth.speed(2.0)) {
                    isRevealed.toggle()
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: isRevealed ? "eye.slash" : "eye")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(textStyle == .white ? .white : .secondary)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(displayLabel)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(textStyle == .white ? .white : .primary)
                            .multilineTextAlignment(.leading)

                        Text(
                            isRevealed
                                ? String(localized: "Spoiler.TapToHide", table: "Articles")
                                : String(localized: "Spoiler.TapToReveal", table: "Articles")
                        )
                        .font(.caption)
                        .foregroundStyle(textStyle == .white ? .white.opacity(0.75) : .secondary)
                    }

                    Spacer(minLength: 0)

                    Image(systemName: isRevealed ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(textStyle == .white ? .white.opacity(0.75) : .secondary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    textStyle == .white ? Color.white.opacity(0.14) : Color(.secondarySystemGroupedBackground),
                    in: .rect(cornerRadius: 12)
                )
            }
            .buttonStyle(.plain)

            if isRevealed, !content.isEmpty {
                ContentBlockStack(
                    text: content,
                    textStyle: textStyle,
                    font: font,
                    imageNamespace: imageNamespace,
                    onImageTap: onImageTap,
                    onLinkTap: onLinkTap
                )
                .transition(.opacity)
            }
        }
    }
}
