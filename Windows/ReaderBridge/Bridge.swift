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
            #endif
            if feedManager == nil { feedManager = FeedManager() }
            return (["storage": AppGroup.storageURL.path], nil)
        case "sidebar":
            return (Encoding.sidebar(try manager), nil)
        case "articles":
            let location = try Location(json["location"])
            let unreadOnly = json["unreadOnly"] as? Bool ?? false
            return (job { [manager = try self.manager] in
                var articles = await location.articles(in: manager)
                if unreadOnly { articles = articles.filter { !manager.isRead($0) } }
                return articles.map { Encoding.article($0, in: manager) }
            }, nil)
        case "content":
            let article = try article(json)
            let feed = try manager.feed(forArticle: article)
            return (job {
                let result = await ContentResolver(article: article, feed: feed).extract()
                let text = [result.text, article.content, article.summary].compactMap { $0 }.first { !$0.isEmpty } ?? ""
                return Encoding.content(text: text, result: result, article: article)
            }, nil)
        case "markRead":
            let manager = try manager
            let article = try article(json)
            let read = json["read"] as? Bool ?? true
            if manager.isRead(article) != read { manager.toggleRead(article) }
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
        case "discover":
            guard let input = json["url"] as? String else { throw BridgeError.missing("url") }
            return (job { await Discovery.feeds(for: input).map(Encoding.discovered) }, nil)
        case "addFeed":
            let manager = try manager
            guard let url = json["url"] as? String else { throw BridgeError.missing("url") }
            let title = json["title"] as? String ?? url
            let siteURL = json["siteURL"] as? String ?? url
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
        case "importOPML":
            guard let payload else { throw BridgeError.missing("payload") }
            return (try manager.importOPML(data: payload, overwrite: false), nil)
        case "exportOPML":
            return (nil, Data(try manager.exportOPML().utf8))
        default:
            throw BridgeError.unknownCommand(command)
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
