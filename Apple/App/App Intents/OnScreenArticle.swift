import AppIntents
import Hanami
import SwiftUI

extension View {

    func onScreenArticle(_ article: Article?) -> some View {
        userActivity(
            OnScreenArticle.activityType,
            isActive: article.map { !$0.isEphemeral } ?? false
        ) { activity in
            guard let article else { return }
            activity.title = article.title
            activity.appEntityIdentifier = EntityIdentifier(
                for: ArticleEntity.self,
                identifier: String(article.id)
            )
        }
    }
}

enum OnScreenArticle {
    static let activityType = "com.tsubuzaki.SakuraRSS.viewingContent"
}
