import Hanami
import SwiftUI

struct YouTubeSubscriptionRow: View {

    let subscription: YouTubeSubscription
    let isAlreadyAdded: Bool
    let isSelected: Bool
    let toggle: () -> Void

    var body: some View {
        Button {
            guard !isAlreadyAdded else { return }
            toggle()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: isAlreadyAdded || isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected && !isAlreadyAdded ? Color.accentColor : Color.secondary)
                YouTubeChannelAvatar(url: subscription.avatarURL)
                    .opacity(isAlreadyAdded ? 0.5 : 1)
                VStack(alignment: .leading, spacing: 2) {
                    Text(subscription.title)
                        .foregroundStyle(isAlreadyAdded ? .secondary : .primary)
                    if let handle = subscription.handle {
                        Text(handle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if isAlreadyAdded {
                    Text(String(localized: "YouTube.ImportSubscriptions.Added", table: "Integrations"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(isAlreadyAdded)
    }
}
