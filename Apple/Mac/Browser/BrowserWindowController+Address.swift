import AppKit
import SwiftUI
import Hanami

extension BrowserWindowController {

    func commitAddress(_ kind: AddressSuggestion.Kind) {
        switch kind {
        case .location(let location):
            navigate(to: location)
        case .searchContent(let query, let scope):
            navigate(to: .search(query, scope))
        case .discoverFeeds(let urlString):
            presentAddFeedSheet(for: urlString)
        case .addBookmark(let urlString):
            Task { await feedManager.addExternalBookmark(url: urlString) }
        }
    }

    func presentAddFeedSheet(for urlString: String) {
        contentViewController?.presentHostedSheet(AddFeedSheet(
            feedManager: feedManager,
            session: FeedDiscoverySession(urlString: urlString)
        ))
    }
}
