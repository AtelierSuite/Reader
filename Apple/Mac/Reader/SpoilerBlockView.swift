import Hanami
import SwiftUI

struct SpoilerBlockView: View {

    let label: String
    let content: String
    @State private var isRevealed = false

    private var displayLabel: String {
        label.isEmpty ? String(localized: "Spoiler.DefaultLabel", table: "Articles") : label
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isRevealed.toggle()
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: isRevealed ? "eye.slash" : "eye")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(displayLabel)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)

                        Text(
                            isRevealed
                                ? String(localized: "Spoiler.TapToHide", table: "Articles")
                                : String(localized: "Spoiler.TapToReveal", table: "Articles")
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 0)

                    Image(systemName: isRevealed ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quinary, in: .rect(cornerRadius: 8))
            }
            .buttonStyle(.plain)

            if isRevealed, !content.isEmpty {
                let blocks = ContentBlock.cachedIdentifiedBlocks(content)
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(blocks) { identified in
                        ContentBlockView(block: identified.block)
                    }
                }
                .transition(.opacity)
            }
        }
    }
}
