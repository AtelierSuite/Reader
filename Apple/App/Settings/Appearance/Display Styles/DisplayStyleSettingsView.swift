import SwiftUI
import Hanami

/// Every page's display style in one place: the default, the shared pages, then each feed.
struct DisplayStyleSettingsView: View {

    @Environment(FeedManager.self) private var feedManager

    private var sharedPages: [DisplayStylePage] {
        [
            DisplayStylePage(kind: .fallback, title: String(localized: "DefaultDisplayStyle", table: "Settings")),
            DisplayStylePage(kind: .search, title: String(localized: "Tab.Search", table: "Search"))
        ]
    }

    private var collectionPages: [DisplayStylePage] {
        let groupedFeeds = feedManager.feeds.groupedByFeedSection()
        let sections = FeedSection.displayOrder.filter { groupedFeeds[$0]?.isEmpty == false }
        return [DisplayStylePage(kind: .allContent, title: String(localized: "Location.AllContent", table: "Browser"))]
            + sections.map { DisplayStylePage(kind: .section($0), title: $0.localizedTitle) }
            + feedManager.lists.map { DisplayStylePage(kind: .list(id: $0.id), title: $0.name) }
            + [DisplayStylePage(kind: .bookmarks, title: String(localized: "Location.Bookmarks", table: "Browser"))]
    }

    private var feedPages: [DisplayStylePage] {
        feedManager.feeds
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            .map { DisplayStylePage(kind: .feed(id: $0.id), title: $0.title) }
    }

    var body: some View {
        List {
            Section {
                ForEach(sharedPages) { page in
                    DisplayStylePageRow(page: page)
                }
            }
            Section {
                ForEach(collectionPages) { page in
                    DisplayStylePageRow(page: page)
                }
            } header: {
                Text(String(localized: "DisplayStyles.Pages", table: "Settings"))
            }
            if !feedPages.isEmpty {
                Section {
                    ForEach(feedPages) { page in
                        DisplayStylePageRow(page: page)
                    }
                } header: {
                    Text(String(localized: "Section.Feeds", table: "Settings"))
                }
            }
        }
        .settingsListStyle()
        .navigationTitle(String(localized: "Section.DisplayStyles", table: "Settings"))
        .toolbarTitleDisplayMode(.inline)
    }
}
