import AppIntents
#if os(iOS)
import EnhancedNavigation
#endif
import Hanami
import SwiftUI

extension View {

    func onScreenArticle(_ article: Article?) -> some View {
        modifier(OnScreenArticleModifier(article: article))
    }
}

enum OnScreenArticle {
    static let activityType = "com.tsubuzaki.SakuraRSS.viewingContent"
}

private struct OnScreenArticleModifier: ViewModifier {

    let article: Article?
    #if os(iOS)
    @Environment(BrowserTabStore.self) private var store: BrowserTabStore?
    @Environment(\.browserTabID) private var tabID
    @Environment(\.browserPathToken) private var pathToken
    #endif

    func body(content: Content) -> some View {
        content
            .userActivity(OnScreenArticle.activityType, isActive: isOnScreen) { activity in
                guard let article else { return }
                activity.title = article.title
                activity.isEligibleForHandoff = false
                activity.isEligibleForSearch = false
                activity.appEntityIdentifier = EntityIdentifier(
                    for: ArticleEntity.self,
                    identifier: String(article.id)
                )
            }
    }

    /// Mounted pages in background tabs or under a pushed page aren't "this".
    private var isOnScreen: Bool {
        guard let article, !article.isEphemeral else { return false }
        #if os(iOS)
        if let store, let tabID {
            guard store.selectedTabID == tabID else { return false }
            if let pathToken {
                return store.displayedPathToken(for: tabID) == pathToken
            }
        }
        #endif
        return true
    }
}
