import SwiftUI
import Hanami

struct DisplayStylePageRow: View {

    @Environment(FeedManager.self) private var feedManager
    let page: DisplayStylePage
    // Read so the row follows a style changed on its detail page.
    @AppStorage private var storedStyle: String?

    init(page: DisplayStylePage) {
        self.page = page
        _storedStyle = AppStorage(page.storageKey)
    }

    var body: some View {
        NavigationLink {
            DisplayStylePageDetailView(page: page)
        } label: {
            HStack(spacing: 12) {
                icon
                Text(page.title)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                let _ = storedStyle
                Text(page.style(in: feedManager).localizedName)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var icon: some View {
        if case .feed(let feedID) = page.kind, let feed = feedManager.feedsByID[feedID] {
            FeedIcon(feed: feed, size: 28, cornerRadius: 6)
        } else {
            Image(systemName: page.symbol)
                .foregroundStyle(.tint)
                .frame(width: 28, height: 28)
        }
    }
}
