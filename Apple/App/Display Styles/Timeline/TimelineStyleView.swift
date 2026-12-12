import SwiftUI
import Hanami

struct TimelineStyleView: View {

    let articles: [Article]
    var onLoadMore: (() -> Void)?
    var headerView: AnyView?
    var usesStackLayout: Bool = false
    @AppStorage(DisplayStyleOptions.storageKey(for: .timeline)) private var styleOptions = DisplayStyleOptions()
    private let dayGroups: [(key: String, articles: [Article])]

    private var activeGroups: [(key: String, articles: [Article])] {
        switch styleOptions.resolvedTimelineGrouping {
        case .day:
            return dayGroups
        case .hour:
            return Self.groupedByHour(from: articles)
        case .none:
            return articles.isEmpty ? [] : [(key: "", articles: articles)]
        }
    }

    private var showsFeaturedFirst: Bool {
        styleOptions.showFeaturedFirst ?? true
    }

    init(
        articles: [Article],
        onLoadMore: (() -> Void)? = nil,
        headerView: AnyView? = nil,
        usesStackLayout: Bool = false
    ) {
        self.articles = articles
        self.onLoadMore = onLoadMore
        self.headerView = headerView
        self.usesStackLayout = usesStackLayout
        self.dayGroups = Self.groupedArticles(from: articles)
    }

    var body: some View {
        if usesStackLayout {
            stackLayout
        } else {
            listLayout
        }
    }

    private var listLayout: some View {
        List {
            if let headerView {
                headerView
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets())
            }
            ForEach(Array(activeGroups.enumerated()), id: \.element.key) { groupIndex, group in
                Section {
                    ForEach(Array(group.articles.enumerated()), id: \.element.id) { index, article in
                        ZStack {
                            ArticleLink(article: article, label: {
                                EmptyView()
                            })
                            .opacity(0)

                            TimelineRow(
                                article: article,
                                isFirst: index == 0,
                                isLast: index == group.articles.count - 1,
                                isFeatured: showsFeaturedFirst && groupIndex == 0 && index == 0
                            )
                            .markReadOnScroll(article: article)
                        }
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                        .listRowSeparator(.hidden)
                        .listRowSpacing(0)
                        .contextMenu {
                            rowContextMenu(for: article)
                        }
                    }
                } header: {
                    if !group.key.isEmpty {
                        sectionHeader(group.key)
                    }
                }
            }

            if let onLoadMore {
                LoadMoreFooter(action: onLoadMore)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .listSectionSpacing(.compact)
        .environment(\.defaultMinListHeaderHeight, 0)
        .trackScrollActivity()
        .loadsMoreNearEnd(onLoadMore)
    }

    private var stackLayout: some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: 0) {
                if let headerView {
                    headerView
                }
                ForEach(Array(activeGroups.enumerated()), id: \.element.key) { groupIndex, group in
                    if !group.key.isEmpty {
                        sectionHeader(group.key)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16)
                            .padding(.top, groupIndex == 0 ? 4 : 12)
                            .padding(.bottom, 4)
                    }
                    ForEach(Array(group.articles.enumerated()), id: \.element.id) { index, article in
                        ArticleLink(article: article, label: {
                            TimelineRow(
                                article: article,
                                isFirst: index == 0,
                                isLast: index == group.articles.count - 1,
                                isFeatured: showsFeaturedFirst && groupIndex == 0 && index == 0
                            )
                            .markReadOnScroll(article: article)
                            .contentShape(.rect)
                        })
                        .buttonStyle(.plain)
                        .padding(.horizontal, 16)
                        .contextMenu {
                            rowContextMenu(for: article)
                        }
                        // Lazy containers reuse the context menu interaction, which can
                        // present the previously long-pressed item's menu without an
                        // explicit identity.
                        .id(article.id)
                    }
                }

                if let onLoadMore {
                    LoadMoreFooter(action: onLoadMore)
                }
            }
        }
        .trackScrollActivity()
        .loadsMoreNearEnd(onLoadMore)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.subheadline)
            .fontWeight(.semibold)
            .foregroundStyle(.secondary)
            .textCase(nil)
    }

    @ViewBuilder
    private func rowContextMenu(for article: Article) -> some View {
        ArticleReadMenuButton(article: article)
        ArticleBookmarkMenuButton(article: article)
        ArticleGoToFeedMenuButton(article: article)
        BookmarkMenuItems(article: article)
    }

    private static func groupedByHour(from articles: [Article]) -> [(key: String, articles: [Article])] {
        let calendar = Calendar.current
        var groups: [(key: String, articles: [Article])] = []
        var currentKey: String?
        var currentArticles: [Article] = []
        var currentHour: DateInterval?

        for article in articles {
            let key: String
            if let date = article.publishedDate, let currentHour, let currentKey, currentHour.contains(date) {
                key = currentKey
            } else if let date = article.publishedDate {
                let dayTitle = daySectionTitle(for: date, calendar: calendar)
                let hourInterval = calendar.dateInterval(of: .hour, for: date)
                let hourTitle = (hourInterval?.start ?? date).formatted(date: .omitted, time: .shortened)
                key = "\(dayTitle) · \(hourTitle)"
                currentHour = hourInterval
            } else {
                key = String(localized: "Timeline.Earlier", table: "Articles")
                currentHour = nil
            }
            if key == currentKey {
                currentArticles.append(article)
            } else {
                if let currentKey, !currentArticles.isEmpty {
                    groups.append((key: currentKey, articles: currentArticles))
                }
                currentKey = key
                currentArticles = [article]
            }
        }
        if let currentKey, !currentArticles.isEmpty {
            groups.append((key: currentKey, articles: currentArticles))
        }
        return groups
    }

    private static func groupedArticles(from articles: [Article]) -> [(key: String, articles: [Article])] {
        let calendar = Calendar.current
        var groups: [(key: String, articles: [Article])] = []
        var currentKey: String?
        var currentArticles: [Article] = []
        var currentDay: DateInterval?

        for article in articles {
            let key: String
            if let date = article.publishedDate, let currentDay, let currentKey, currentDay.contains(date) {
                key = currentKey
            } else {
                key = daySectionTitle(for: article.publishedDate, calendar: calendar)
                currentDay = article.publishedDate.flatMap { calendar.dateInterval(of: .day, for: $0) }
            }
            if key == currentKey {
                currentArticles.append(article)
            } else {
                if let currentKey, !currentArticles.isEmpty {
                    groups.append((key: currentKey, articles: currentArticles))
                }
                currentKey = key
                currentArticles = [article]
            }
        }
        if let currentKey, !currentArticles.isEmpty {
            groups.append((key: currentKey, articles: currentArticles))
        }
        return groups
    }

    private static func daySectionTitle(for date: Date?, calendar: Calendar) -> String {
        guard let date else {
            return String(localized: "Timeline.Earlier", table: "Articles")
        }
        if calendar.isDateInToday(date) {
            return String(localized: "Timeline.Today", table: "Articles")
        }
        if calendar.isDateInYesterday(date) {
            return String(localized: "Timeline.Yesterday", table: "Articles")
        }
        return Self.daySectionFormatter.string(from: date)
    }

    private static let daySectionFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.doesRelativeDateFormatting = false
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()
}
