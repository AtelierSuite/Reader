import Foundation
import Hanami

/// Quick Access: which pages the sidebar and Today show, and in what order, shared with the Mac
/// through `TodayQuickAccessPreferences`.
@MainActor
enum QuickAccess {

    static func items(in manager: FeedManager) -> [TodayQuickAccessItem] {
        let followedSections = Set(manager.feeds.map(\.feedSection))
        let sections = FeedSection.displayOrder.filter { followedSections.contains($0) }
        let lists = manager.lists.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return sections.map { .feedSection($0) } + [.allContent, .bookmarks] + lists.map { .list($0.id) }
    }

    static func location(_ item: TodayQuickAccessItem) -> String? {
        switch item {
        case .allContent: "allContent"
        case .bookmarks: "bookmarks"
        case .feedSection(let section): "section:\(section.rawValue)"
        case .list(let id): "list:\(id)"
        case .following, .topics, .analytics: nil
        }
    }

    static func json(in manager: FeedManager) -> [[String: Any]] {
        let preferences = TodayQuickAccessPreferences.shared
        return preferences.ordered(items(in: manager)).compactMap { item in
            location(item).map { ["id": item.id, "location": $0, "hidden": preferences.isHidden(item)] }
        }
    }

    static func perform(_ command: String, _ json: [String: Any], in manager: FeedManager) -> (handled: Bool, result: Any?) {
        let preferences = TodayQuickAccessPreferences.shared
        let all = items(in: manager)
        switch command {
        case "quickAccess":
            return (true, ["items": Self.json(in: manager), "customized": preferences.isCustomized])
        case "setQuickAccessHidden":
            guard let id = json["id"] as? String, let item = all.first(where: { $0.id == id }) else { return (true, nil) }
            preferences.setHidden(json["hidden"] as? Bool ?? false, for: item)
            manager.bumpDataRevision()
            return (true, nil)
        case "saveQuickAccessOrder":
            let ids = json["ids"] as? [String] ?? []
            preferences.saveOrder(ids.compactMap { id in all.first { $0.id == id } })
            manager.bumpDataRevision()
            return (true, nil)
        case "resetQuickAccess":
            preferences.reset()
            manager.bumpDataRevision()
            return (true, nil)
        default:
            return (false, nil)
        }
    }
}
