#if DEBUG && ATELIER_SCREENSHOTS && targetEnvironment(simulator)
import Foundation
import Hanami

enum ScreenshotLibrary {
    static func prepare() {
        URLProtocol.registerClass(ScreenshotNetwork.self)
        let defaults = UserDefaults.standard
        let library = AppGroup.storageURL
        let index = try! String(contentsOf: library.appendingPathComponent("ids.tsv"), encoding: .utf8)
        let identifiers = Dictionary(uniqueKeysWithValues: index.split(separator: "\n").map { line in
            let parts = line.split(separator: "\t")
            return (String(parts[0]), Int(parts[1])!)
        })
        let tab = "5A4B0000-0000-4000-8000-000000000001"
        let root: String
        var otherTabs = [String]()
        let page: [String: Any]?
        switch defaults.string(forKey: "ScreenshotPage") {
        case "allContent":
            root = "allContent"
            page = nil
        case "feeds":
            root = "feeds"
            page = nil
        case "article":
            root = "feed:\(identifiers["kronos"]!)"
            page = ["article": ["_0": identifiers["article:schale-open-house"]!]]
        case "podcasts":
            root = "feed:\(identifiers["after-hours"]!)"
            page = nil
        case "list":
            root = "list:\(identifiers["list:Millennium"]!)"
            page = nil
        case "videos":
            defaults.set("video", forKey: "Display.Style.list.\(identifiers["list:Videos"]!)")
            root = "list:\(identifiers["list:Videos"]!)"
            page = nil
        case "tabs":
            root = "allContent"
            if defaults.bool(forKey: "ScreenshotVideoGrid") {
                defaults.set("video", forKey: "Display.Style.\(identifiers["momoi-midori"]!)")
            }
            otherTabs = ["kronos", "gamedev", "after-hours", "momoi-midori", "trinity-gazette"].map {
                "feed:\(identifiers[$0]!)"
            }
            page = nil
        case "bookmarks":
            root = "startPage"
            page = ["bookmarks": [String: String]()]
        default: fatalError("Unknown screenshot page")
        }
        defaults.set(true, forKey: "Onboarding.Completed")
        defaults.set(false, forKey: TodayWeatherService.enabledKey)
        defaults.set(false, forKey: "BackgroundRefresh.Enabled")
        defaults.set(false, forKey: "App.FetchOnStartup")
        defaults.set(false, forKey: "Intelligence.ContentInsights.Enabled")
        let identifiersForTabs = otherTabs.indices.map { "5A4B0000-0000-4000-8000-00000000000\($0 + 2)" }
        defaults.set([root] + otherTabs, forKey: "Browser.TabTokens")
        defaults.set([tab] + identifiersForTabs, forKey: "Browser.TabIDs")
        defaults.set(0, forKey: "Browser.SelectedTabIndex")
        if let page {
            let history: [[String: Any]] = [
                ["title": "", "symbolName": "square.grid.2x2"],
                ["title": "", "symbolName": "doc.text", "pathToken": page]
            ]
            let data = try! JSONSerialization.data(withJSONObject: [tab: history])
            defaults.set(data, forKey: "Browser.PageHistories")
        } else {
            defaults.removeObject(forKey: "Browser.PageHistories")
        }
    }
}
#endif
