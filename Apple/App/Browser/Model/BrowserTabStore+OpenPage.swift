import EnhancedNavigation
import UIKit
import Hanami

extension TabNavigationStore where Root == BrowserLocation, Identity == BrowserPageIdentity {

    func openPage(_ urlString: String) {
        guard ContentOpenMode.opensInReader(urlString) else {
            if let url = URL(string: urlString) {
                UIApplication.shared.open(url)
            }
            return
        }
        push(EphemeralArticleDestination(
            article: .ephemeral(url: urlString, title: urlString),
            mode: .viewer,
            textMode: .auto
        ))
    }
}
