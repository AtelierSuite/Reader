import SwiftUI
import Hanami

struct ScrollEndOfFeedPage: View {

    let pageSize: CGSize
    let onBackToTop: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.85)

            ContentUnavailableView {
                Label(
                    String(
                        localized: "Scroll.EndOfFeed.Title",
                        table: "Articles"
                    ),
                    systemImage: "checkmark.circle"
                )
                .foregroundStyle(.white)
            } actions: {
                Button {
                    onBackToTop()
                } label: {
                    Label(
                        String(
                            localized: "Scroll.EndOfFeed.BackToTop",
                            table: "Articles"
                        ),
                        systemImage: "arrow.up"
                    )
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                }
                .compatibleGlassButtonStyle()
                .buttonBorderShape(.capsule)
                .foregroundStyle(.white)
                .padding(.top, 24)
            }
        }
        .frame(width: pageSize.width, height: pageSize.height)
    }
}
