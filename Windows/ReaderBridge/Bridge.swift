import Foundation
import Hanami

/// Dispatches the host's JSON requests to Hanami. Quick requests answer at once; network work
/// starts a job whose result arrives through `drainEvents`.
@MainActor
final class Bridge {

    static let shared = Bridge()

    private var feedManager: FeedManager?
    private var events: [[String: Any]] = []
    private var nextJobID = 1
    private var observedRevision = -1
    private var observedRefresh: (Int, Int, Bool) = (0, 0, false)
    private var lastAnnouncementDrain = Date.distantPast

    func handle(_ request: Data, payload: Data?) -> (Data, Data?) {
        do {
            guard let json = try JSONSerialization.jsonObject(with: request) as? [String: Any],
                  let command = json["cmd"] as? String else {
                return (Self.encode(["ok": false, "error": "Malformed request"]), nil)
            }
            let (result, output) = try perform(command, json, payload: payload)
            return (Self.encode(["ok": true, "result": result ?? NSNull()]), output)
        } catch {
            return (Self.encode(["ok": false, "error": String(describing: error)]), nil)
        }
    }

    func drainEvents() -> Data {
        if let feedManager {
            if feedManager.dataRevision != observedRevision {
                observedRevision = feedManager.dataRevision
                events.append(["type": "changed"])
            }
            let refresh = (feedManager.refreshCompleted, feedManager.refreshTotal, feedManager.isLoading)
            if refresh != observedRefresh {
                observedRefresh = refresh
                events.append([
                    "type": "refresh", "completed": refresh.0, "total": refresh.1, "loading": refresh.2,
                ])
            }
        }
        #if !canImport(Darwin)
        if feedManager != nil {
            PortableDefaults.saveIfChanged()
        }
        if feedManager != nil, Date().timeIntervalSince(lastAnnouncementDrain) > 1 {
            lastAnnouncementDrain = Date()
            Task { @MainActor in
                let (announcements, silenced) = await NewContentNotifier.shared.drain()
                for announcement in announcements {
                    self.events.append([
                        "type": "notify", "id": announcement.articleID, "feedID": announcement.feedID,
                        "title": announcement.title, "subtitle": announcement.subtitle ?? NSNull(), "body": announcement.body,
                    ])
                }
                for feedID in silenced { self.events.append(["type": "silence", "feedID": feedID]) }
            }
        }
        #endif
        let drained = events
        events.removeAll()
        return Self.encode(drained)
    }

    private var manager: FeedManager {
        get throws {
            guard let feedManager else { throw BridgeError.notStarted }
            return feedManager
        }
    }

    private func perform(_ command: String, _ json: [String: Any], payload: Data?) throws -> (Any?, Data?) {
        switch command {
        case "init":
            #if !canImport(Darwin)
            if let strings = json["strings"] as? [String: String] {
                PortableLocalization.strings = strings
            }
            if feedManager == nil { PortableDefaults.load() }
            #endif
            if feedManager == nil {
                feedManager = FeedManager()
                #if !canImport(Darwin)
                PortableDefaults.saveIfChanged()
                #endif
            }
            return (["storage": AppGroup.storageURL.path], nil)
        case "sidebar":
            let manager = try manager
            return (Encoding.sidebar(manager).merging([
                "bookmarks": Bookmarks.sidebar(manager),
                "quickAccess": QuickAccess.json(in: manager),
            ]) { $1 }, nil)
        case "articles":
            let location = try Location(json["location"])
            let unreadOnly = json["unreadOnly"] as? Bool ?? false
            return (job { [manager = try self.manager] in
                var articles = await Bookmarks.browse(await location.articles(in: manager), location: location, json: json, in: manager)
                let options = PageOptions(
                    location: location, manager: manager,
                    hasImages: articles.contains { $0.imageURL != nil },
                    hasAudio: articles.contains { $0.audioURL != nil }
                )
                if unreadOnly { articles = articles.filter { !manager.isRead($0) } }
                return [
                    "articles": articles.map { Encoding.article($0, in: manager) },
                    "page": options.json,
                ]
            }, nil)
        case "setHidesRead":
            let manager = try manager
            guard let pageKey = try Location(json["location"]).pageKey(in: manager) else { return (nil, nil) }
            manager.setHidesReadContent(json["value"] as? Bool ?? false, onPage: pageKey)
            return (nil, nil)
        case "setStyle":
            let key = try Location(json["location"]).styleKey
            try manager.setDisplayStyle(json["style"] as? String, forPageKey: key)
            return (nil, nil)
        case "content":
            let article = try article(json)
            let feed = try manager.feed(forArticle: article)
            return (job {
                let result = await ContentResolver(article: article, feed: feed).extract()
                let text = [result.text, article.content, article.summary].compactMap { $0 }.first { !$0.isEmpty } ?? ""
                return Encoding.content(text: text, result: result, article: article)
            }, nil)
        case "pageContent":
            guard let url = json["url"] as? String else { throw BridgeError.missing("url") }
            let article = Article.ephemeral(url: url, title: json["title"] as? String ?? "")
            return (job {
                let result = await ContentResolver(article: article).extract()
                var content = Encoding.content(text: result.text ?? "", result: result, article: article)
                content["title"] = result.metadata.pageTitle ?? NSNull()
                content["imageURL"] = result.metadata.leadImageURL ?? NSNull()
                content["published"] = result.metadata.publishedDate.map { $0.timeIntervalSince1970 } ?? NSNull()
                return content
            }, nil)
        case "youTubePlayer":
            return (YouTube.player(for: try article(json)), nil)
        case "podcastEpisode":
            let article = try article(json)
            return (Podcast.episode(article, feed: try manager.feed(forArticle: article)), nil)
        case "loadPublisherTranscript":
            guard let id = Self.int64(json["id"]) else { throw BridgeError.missing("id") }
            return (job {
                await PublisherTranscriptLoader.shared.loadIfNeeded(articleID: id)
                return Podcast.transcript(id)
            }, nil)
        case "setPodcastDownload":
            guard let id = Self.int64(json["id"]) else { throw BridgeError.missing("id") }
            try Podcast.setDownloadPath(json["path"] as? String, for: id)
            return (nil, nil)
        case "integration":
            guard let service = json["service"] as? String else { throw BridgeError.missing("service") }
            let manager = try manager
            return (job { await Integrations.status(service, in: manager) }, nil)
        case "saveIntegrationCookies":
            guard let service = json["service"] as? String else { throw BridgeError.missing("service") }
            return (Integrations.saveCookies(service, json["cookies"] as? [[String: Any]] ?? []), nil)
        case "signOutIntegration":
            guard let service = json["service"] as? String else { throw BridgeError.missing("service") }
            return (job {
                await Integrations.signOut(service)
                return nil
            }, nil)
        case "signInBluesky":
            guard let identifier = json["identifier"] as? String, let password = json["password"] as? String else {
                throw BridgeError.missing("identifier")
            }
            return (job {
                _ = try await BlueskyProvider.signIn(identifier: identifier, appPassword: password)
                return nil
            }, nil)
        case "youTubeAccount":
            let cookies = Integrations.cookies(json["cookies"] as? [[String: Any]] ?? [])
            return (job { await YouTubeInnerTube.fetchAccount(cookies: cookies) }, nil)
        case "youTubeSubscriptions":
            let manager = try manager
            let entries = json["cookies"] as? [[String: Any]] ?? []
            return (job { try await Integrations.youTubeSubscriptions(entries, in: manager) }, nil)
        case "importYouTubeSubscriptions":
            return (try Integrations.importYouTubeSubscriptions(json["subscriptions"] as? [[String: Any]] ?? [], in: try manager), nil)
        case "addFollowingFeed":
            let manager = try manager
            let service = json["service"] as? String
            return (job {
                if service == "bluesky" { try await manager.addBlueskyFollowingFeed() } else { try await manager.addPixivFollowingFeed() }
                return nil
            }, nil)
        case "removeSurplusAutoDownloads":
            PodcastDownloadManager.shared.removeSurplusAutoDownloads()
            return (nil, nil)
        case "podcastStorage":
            return (["bytes": Podcast.storageUsed()], nil)
        case "deleteAllPodcastDownloads":
            try Podcast.deleteAllDownloads()
            try manager.bumpDataRevision()
            return (nil, nil)
        case "saveYouTubePosition":
            guard let url = json["url"] as? String else { throw BridgeError.missing("url") }
            YouTube.savePosition(url: url, position: json["position"] as? Double ?? 0, duration: json["duration"] as? Double ?? 0)
            return (nil, nil)
        case "resolveIcon":
            let feed = try self.feed(json)
            return (job { await IconLookup.resolve(feed: feed) ?? NSNull() }, nil)
        case "today":
            let manager = try manager
            let podcastIDs = manager.feeds.filter(\.isPodcast).map(\.id)
            let videoIDs = manager.feeds.filter { $0.isYouTubeFeed || $0.isVimeoFeed }.map(\.id)
            let unread = manager.articles(limit: 6, requireUnread: true)
            let recent = unread.isEmpty ? manager.articles(limit: 6) : unread
            return (job {
                let loaded = await Task.detached {
                    let database = DatabaseManager.shared
                    return (
                        podcasts: (try? database.articlesList(forFeedIDs: podcastIDs, limit: 20, requireUnread: true)) ?? [],
                        videos: (try? database.articlesList(forFeedIDs: videoIDs, limit: 20, requireUnread: true)) ?? [],
                        bookmarks: (try? database.bookmarkedArticles(limit: 20)) ?? [],
                        recents: (try? database.recentlyAccessedArticles()) ?? []
                    )
                }.value
                let encode = { (articles: [Article]) in articles.map { Encoding.article($0, in: manager) } }
                return [
                    "recent": encode(recent),
                    "podcasts": encode(loaded.podcasts),
                    "videos": encode(loaded.videos),
                    "bookmarks": encode(loaded.bookmarks),
                    "recents": encode(loaded.recents),
                ]
            }, nil)
        case "markRead":
            let manager = try manager
            let article = try article(json)
            let read = json["read"] as? Bool ?? true
            if read, json["onScroll"] as? Bool == true { manager.markReadOnScroll(article) } else if read { manager.markRead(article) } else if manager.isRead(article) { manager.toggleRead(article) }
            return (nil, nil)
        case "toggleBookmark":
            try manager.toggleBookmark(article(json))
            return (nil, nil)
        case "markAllRead":
            try Location(json["location"]).markAllRead(in: manager)
            return (nil, nil)
        case "refresh":
            let manager = try manager
            let location = try Location(json["location"] ?? "allContent")
            return (job {
                await location.refresh(in: manager)
                return nil
            }, nil)
        case "article":
            return (Encoding.article(try article(json), in: try manager), nil)
        case "refreshNotifying":
            let manager = try manager
            return (job {
                await manager.refreshFeeds(scope: "Notifications", feeds: manager.notifyingFeeds)
                return nil
            }, nil)
        case "notificationCheckInterval":
            return (NewContentNotifications.activeCheckIntervalMinutes() ?? 0, nil)
        case "discover":
            guard let input = json["url"] as? String else { throw BridgeError.missing("url") }
            return (job {
                let outcome = await Discovery.discover(for: input)
                let payload: [String: Any] = [
                    "feeds": outcome.feeds.map(Encoding.discovered),
                    "error": (outcome.error as Any?) ?? NSNull(),
                ]
                return payload
            }, nil)
        case "addFeed":
            let manager = try manager
            guard let url = json["url"] as? String else { throw BridgeError.missing("url") }
            let title = json["title"] as? String ?? url
            let siteURL = json["siteURL"] as? String ?? FeedProviderRegistry.inferredSiteURL(forFeedURL: url) ?? ""
            return (job {
                let feed = try await manager.addFeedFetchingMetadata(url: url, title: title, siteURL: siteURL)
                return feed.map { Encoding.feed($0, in: manager) }
            }, nil)
        case "deleteFeed":
            let manager = try manager
            guard let id = Self.int64(json["id"]), let feed = manager.feedsByID[id] else {
                throw BridgeError.missing("id")
            }
            try manager.deleteFeed(feed)
            return (nil, nil)
        case "exportLogs":
            let logs = LogManager.shared
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            for module in logs.availableModules() {
                try logs.contents(for: module).write(
                    to: directory.appendingPathComponent(module + ".log"), atomically: true, encoding: .utf8
                )
            }
            return (["directory": directory.path], nil)
        case "feedDetails":
            let manager = try manager
            return (Editing.feedDetails(try feed(json), in: manager), nil)
        case "updateFeed":
            let manager = try manager
            Editing.updateFeed(try feed(json), with: json, in: manager)
            return (nil, nil)
        case "setListMembership":
            let manager = try manager
            guard let listID = Self.int64(json["listID"]), let list = manager.lists.first(where: { $0.id == listID }) else {
                throw BridgeError.missing("listID")
            }
            Editing.setMembership(feed: try feed(json), list: list, isMember: json["member"] as? Bool ?? true, in: manager)
            return (nil, nil)
        case "listDetails":
            let manager = try manager
            guard let id = Self.int64(json["id"]), let list = manager.lists.first(where: { $0.id == id }) else {
                throw BridgeError.missing("id")
            }
            return (Editing.listDetails(list, in: manager), nil)
        case "listRules":
            let manager = try manager
            guard let id = Self.int64(json["id"]), let list = manager.lists.first(where: { $0.id == id }) else {
                throw BridgeError.missing("id")
            }
            return ([
                "allowedKeywords": manager.allowedKeywords(for: list),
                "mutedKeywords": manager.mutedKeywords(for: list),
                "mutedAuthors": manager.mutedAuthors(for: list),
                "authors": Array(manager.uniqueAuthorsInList(list).prefix(30)),
            ], nil)
        case "saveListRules":
            let manager = try manager
            guard let id = Self.int64(json["id"]), let list = manager.lists.first(where: { $0.id == id }) else {
                throw BridgeError.missing("id")
            }
            if let words = json["allowedKeywords"] as? [String] { manager.saveAllowedKeywords(words, for: list) }
            if let words = json["mutedKeywords"] as? [String] { manager.saveMutedKeywords(words, for: list) }
            if let words = json["mutedAuthors"] as? [String] { manager.saveMutedAuthors(words, for: list) }
            return (nil, nil)
        case "saveList":
            return (try Editing.saveList(json, in: manager), nil)
        case "deleteList":
            let manager = try manager
            guard let id = Self.int64(json["id"]), let list = manager.lists.first(where: { $0.id == id }) else {
                throw BridgeError.missing("id")
            }
            manager.deleteList(list)
            return (nil, nil)
        case "defaults":
            let keys = json["keys"] as? [String] ?? []
            var values: [String: Any] = [:]
            for key in keys {
                values[key] = UserDefaults.standard.object(forKey: key) ?? NSNull()
            }
            return (values, nil)
        case "setDefault":
            guard let key = json["key"] as? String else { throw BridgeError.missing("key") }
            if let value = json["value"], !(value is NSNull) {
                UserDefaults.standard.set(value, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
            return (nil, nil)
        case "cleanup":
            let manager = try manager
            guard let cutoff = (json["cutoff"] as? String).flatMap(CleanupCutoff.init(rawValue:)),
                  let date = cutoff.cutoffDate() else { throw BridgeError.missing("cutoff") }
            let includeBookmarks = json["includeBookmarks"] as? Bool ?? false
            return (job {
                await manager.deleteArticlesAndVacuum(olderThan: date, includeBookmarks: includeBookmarks)
                return nil
            }, nil)
        case "importOPML":
            guard let payload else { throw BridgeError.missing("payload") }
            return (try manager.importOPML(data: payload, overwrite: false), nil)
        case "exportOPML":
            return (nil, Data(try manager.exportOPML().utf8))
        default:
            let quickAccess = QuickAccess.perform(command, json, in: try manager)
            if quickAccess.handled { return (quickAccess.result, nil) }
            let outcome = try Bookmarks.perform(command, json, in: manager)
            guard outcome.handled else { throw BridgeError.unknownCommand(command) }
            return (outcome.result, outcome.output)
        }
    }

    /// Starts `work` and returns its job number; the outcome is posted as a `job` event.
    private func job(_ work: @escaping @MainActor () async throws -> Any?) -> Int {
        let id = nextJobID
        nextJobID += 1
        Task { @MainActor in
            do {
                let result = try await work()
                self.events.append(["type": "job", "id": id, "ok": true, "result": result ?? NSNull()])
            } catch {
                self.events.append(["type": "job", "id": id, "ok": false, "error": String(describing: error)])
            }
        }
        return id
    }

    private func feed(_ json: [String: Any]) throws -> Feed {
        guard let id = Self.int64(json["id"] ?? json["feedID"]), let feed = try manager.database.feed(byID: id) else {
            throw BridgeError.missing("id")
        }
        return feed
    }

    private func article(_ json: [String: Any]) throws -> Article {
        guard let id = Self.int64(json["id"]) else { throw BridgeError.missing("id") }
        let manager = try manager
        guard let article = manager.article(byID: id) else { throw BridgeError.notFound }
        return article
    }

    static func int64(_ value: Any?) -> Int64? {
        switch value {
        case let number as NSNumber: number.int64Value
        case let string as String: Int64(string)
        default: nil
        }
    }

    static func encode(_ value: Any) -> Data {
        (try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed])) ?? Data("null".utf8)
    }
}

enum BridgeError: Error, CustomStringConvertible {
    case notStarted
    case unknownCommand(String)
    case missing(String)
    case notFound
    case badLocation(String)

    var description: String {
        switch self {
        case .notStarted: "init has not been called"
        case .unknownCommand(let command): "Unknown command \(command)"
        case .missing(let name): "Missing \(name)"
        case .notFound: "Not found"
        case .badLocation(let location): "Unknown location \(location)"
        }
    }
}
