import Foundation
import Hanami

/// The feed editor's tabs and the list editor, as the Mac's Edit Feed and Edit List sheets read
/// and save them.
@MainActor
enum Editing {

    static func feedDetails(_ feed: Feed, in manager: FeedManager) -> [String: Any] {
        let defaults = UserDefaults.standard
        let override = manager.contentOverride(forFeedID: feed.id)
        let fieldNames = ContentOverrideField.allCases.map { ["id": $0.rawValue, "name": $0.localizedName] }
        let styles = FeedDisplayStyleSection.allCases.map { section -> [String: Any] in
            [
                "title": section.localizedTitle,
                "styles": section.styles.map { ["id": $0.rawValue, "name": $0.localizedName] },
            ]
        }
        return [
            "id": feed.id,
            "title": feed.title,
            "url": feed.hasProviderSchemeURL ? feed.siteURL : feed.fetchURL,
            "urlEditable": !feed.hasProviderSchemeURL,
            "description": feed.feedDescription,
            "iconURL": feed.customIconURL.flatMap { $0 == "photo" || $0 == "none" ? nil : $0 } ?? "",
            "defaultIcon": feed.customIconURL == "none",
            "muted": feed.isMuted,
            "openMode": defaults.string(forKey: FeedSyncedSettings.openModeKey(feedID: feed.id)) ?? FeedOpenMode.inAppViewer.rawValue,
            "articleSource": defaults.string(forKey: FeedSyncedSettings.articleSourceKey(feedID: feed.id)) ?? ArticleSource.automatic.rawValue,
            "isGitHubReleasesFeed": GitHubReleases.isReleasesFeedURL(feed.fetchURL),
            "hidesPrereleases": defaults.bool(forKey: GitHubReleases.hidesPrereleasesKey(forFeedID: feed.id)),
            "isLetterboxdFeed": LetterboxdDialect.isFeedURL(feed.fetchURL),
            "hidesWatched": defaults.bool(forKey: LetterboxdDialect.hidesWatchedKey(forFeedID: feed.id)),
            "overridesApply": !feed.isInstagramFeed && !feed.isYouTubePlaylistFeed && !feed.isXFeed,
            "override": [
                "enabled": override?.enabled ?? false,
                "title": (override?.titleField ?? .default).rawValue,
                "body": (override?.bodyField ?? .default).rawValue,
                "author": (override?.authorField ?? .default).rawValue,
            ],
            "fields": fieldNames,
            "style": defaults.string(forKey: "Display.Style.\(feed.id)") ?? NSNull(),
            "styles": styles,
            "allowedKeywords": manager.allowedKeywords(for: feed),
            "mutedKeywords": manager.mutedKeywords(for: feed),
            "mutedAuthors": manager.mutedAuthors(for: feed),
            "authors": Array(manager.uniqueAuthors(for: feed).prefix(30)),
            "listIDs": Array(manager.listIDsForFeed(feed)),
        ]
    }

    /// Saves whichever of the editor's fields the request names.
    static func updateFeed(_ feed: Feed, with json: [String: Any], in manager: FeedManager) {
        if json["title"] != nil || json["url"] != nil || json["iconURL"] != nil || json["defaultIcon"] != nil {
            let title = (json["title"] as? String).map { $0.trimmingCharacters(in: .whitespaces) }
                .flatMap { $0.isEmpty ? nil : $0 } ?? feed.title
            var url = feed.url
            if let entered = json["url"] as? String, !feed.hasProviderSchemeURL, !entered.isEmpty {
                url = feed.isSubstackFeed ? SubstackAuth.wrap(entered) : entered
            }
            var iconURL = feed.customIconURL
            if let useDefault = json["defaultIcon"] as? Bool, useDefault {
                iconURL = "none"
            } else if let entered = json["iconURL"] as? String {
                iconURL = entered.isEmpty ? (feed.customIconURL == "photo" ? "photo" : nil) : entered
            } else if json["defaultIcon"] as? Bool == false, feed.customIconURL == "none" {
                iconURL = nil
            }
            if title != feed.title || url != feed.url || iconURL != feed.customIconURL {
                manager.updateFeedDetails(feed, title: title, url: url, customIconURL: iconURL)
            }
        }
        if let description = json["description"] as? String, description != feed.feedDescription {
            manager.updateFeedDescription(feed, description: description)
        }
        if let muted = json["muted"] as? Bool, muted != feed.isMuted {
            manager.toggleMuted(feed)
        }
        if let notifies = json["notifies"] as? Bool, notifies != feed.notifiesNewContent {
            manager.setNotifiesNewContent(notifies, for: feed)
        }
        if let openMode = json["openMode"] as? String {
            manager.setFeedSetting(openMode, forKey: FeedSyncedSettings.openModeKey(feedID: feed.id), feedID: feed.id)
        }
        if let source = json["articleSource"] as? String {
            manager.setFeedSetting(
                source == ArticleSource.automatic.rawValue ? nil : source,
                forKey: FeedSyncedSettings.articleSourceKey(feedID: feed.id), feedID: feed.id
            )
        }
        if let hidesPrereleases = json["hidesPrereleases"] as? Bool {
            manager.setFeedSetting(
                hidesPrereleases ? true : nil,
                forKey: GitHubReleases.hidesPrereleasesKey(forFeedID: feed.id), feedID: feed.id
            )
        }
        if let hidesWatched = json["hidesWatched"] as? Bool {
            manager.setFeedSetting(
                hidesWatched ? true : nil,
                forKey: LetterboxdDialect.hidesWatchedKey(forFeedID: feed.id), feedID: feed.id
            )
        }
        if let override = json["override"] as? [String: Any] {
            let field = { (name: String) in
                (override[name] as? String).flatMap(ContentOverrideField.init(rawValue:)) ?? .default
            }
            let enabled = override["enabled"] as? Bool ?? false
            manager.setContentOverride(
                enabled ? ContentOverride(
                    feedID: feed.id, enabled: true,
                    titleField: field("title"), bodyField: field("body"), authorField: field("author")
                ) : nil,
                forFeedID: feed.id
            )
        }
        if json.keys.contains("style") {
            manager.setDisplayStyle(json["style"] as? String, forPageKey: String(feed.id))
        }
        if let keywords = json["allowedKeywords"] as? [String] {
            manager.saveAllowedKeywords(keywords, for: feed)
        }
        if let keywords = json["mutedKeywords"] as? [String] {
            manager.saveMutedKeywords(keywords, for: feed)
        }
        if let authors = json["mutedAuthors"] as? [String] {
            manager.saveMutedAuthors(authors, for: feed)
        }
    }

    static func setMembership(feed: Feed, list: FeedList, isMember: Bool, in manager: FeedManager) {
        guard manager.listIDsForFeed(feed).contains(list.id) != isMember else { return }
        if isMember {
            manager.addFeedToList(list, feed: feed)
        } else {
            manager.removeFeedFromList(list, feed: feed)
        }
    }

    static func listDetails(_ list: FeedList, in manager: FeedManager) -> [String: Any] {
        [
            "id": list.id,
            "name": list.name,
            "icon": list.icon,
            "feedIDs": Array(manager.feedIDs(for: list)),
        ]
    }

    /// Creates or updates a list from the list editor, then sets its feeds.
    static func saveList(_ json: [String: Any], in manager: FeedManager) throws -> Int64 {
        let name = (json["name"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { throw BridgeError.missing("name") }
        let icon = json["icon"] as? String ?? "newspaper"
        let id: Int64
        if let existing = Bridge.int64(json["id"]), let list = manager.lists.first(where: { $0.id == existing }) {
            manager.updateList(list, name: name, icon: icon, displayStyle: list.displayStyle)
            id = existing
        } else {
            id = try manager.createList(name: name, icon: icon)
        }
        if let feedIDs = json["feedIDs"] as? [Any], let list = manager.lists.first(where: { $0.id == id }) {
            let wanted = Set(feedIDs.compactMap(Bridge.int64))
            for feed in manager.feeds {
                setMembership(feed: feed, list: list, isMember: wanted.contains(feed.id), in: manager)
            }
        }
        return id
    }
}
