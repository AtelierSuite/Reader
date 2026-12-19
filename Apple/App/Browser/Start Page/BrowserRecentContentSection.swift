import SwiftUI
import Hanami

struct BrowserRecentContentSection: View {

    @Environment(TodayManager.self) private var todayManager

    var body: some View {
        let articles = todayManager.recentContentArticles
        if !articles.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                BrowserStartPageSectionHeader(
                    title: String(localized: "StartPage.RecentContent", table: "Browser")
                )
                VStack(spacing: 0) {
                    ForEach(articles) { article in
                        NavigationLink(value: article) {
                            BrowserRecentContentRow(article: article)
                        }
                        .buttonStyle(.plain)
                        if article.id != articles.last?.id {
                            Divider()
                                .padding(.leading, 62)
                        }
                    }
                }
                .padding(.vertical, 4)
                .compatibleGlassEffect(in: .rect(cornerRadius: 18))
            }
        }
    }
}
