import EnhancedNavigation
import SwiftUI
import Hanami

/// The wide omnibox's popup: the Following grid before anything is typed,
/// suggestions from the top down after.
struct BrowserOmniboxPopupContent: View {

    @Environment(FeedManager.self) private var feedManager
    @Environment(BrowserTabStore.self) private var store
    @Environment(BrowserOmniboxModel.self) private var omnibox

    private var actions: BrowserOmniboxActions {
        BrowserOmniboxActions(store: store, omnibox: omnibox, feedManager: feedManager)
    }

    private var searchTaskKey: OmniboxSearchTaskKey {
        OmniboxSearchTaskKey(query: omnibox.query, scope: omnibox.scope)
    }

    var body: some View {
        VStack(spacing: 0) {
            if let contextualScope = omnibox.contextualScope {
                BrowserOmniboxScopePicker(
                    scope: Bindable(omnibox).scope,
                    contextualScope: contextualScope
                )
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 4)
            }
            if omnibox.query.isEmpty {
                BrowserOmniboxFollowingGrid(
                    openFeed: { feed in actions.open(.feed(feed.id)) },
                    openSection: { section in actions.open(.feedSection(section)) },
                    fitsContent: true
                )
            } else {
                BrowserOmniboxSuggestionList(
                    suggestions: BrowserSuggestionResolver(feedManager: feedManager)
                        .suggestions(
                            for: omnibox.query,
                            contentMatches: omnibox.contentMatches,
                            discoveredFeedURLs: omnibox.discoveredFeedURLs,
                            scope: omnibox.scope
                        ),
                    selectedSuggestionID: omnibox.selectedSuggestionID,
                    apply: actions.apply
                )
            }
        }
        .task(id: searchTaskKey) { await actions.refreshContentMatches() }
        .task(id: searchTaskKey) {
            if omnibox.scope.isScoped {
                omnibox.discovery = nil
                return
            }
            await BrowserOmniboxDiscovery(omnibox: omnibox, feedManager: feedManager).refresh()
        }
    }
}
