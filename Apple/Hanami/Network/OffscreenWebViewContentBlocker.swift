import Foundation
import WebKit

/// Offscreen web views only snapshot the DOM, so resources nobody sees are blocked.
@MainActor
public enum OffscreenWebViewContentBlocker {

    public enum Level: String {
        /// Keeps images, for pages whose layout decides which elements are kept.
        case mediaAndFonts
        case imagesMediaAndFonts

        var resourceTypes: [String] {
            switch self {
            case .mediaAndFonts: ["media", "font"]
            case .imagesMediaAndFonts: ["image", "media", "font"]
            }
        }

        var identifier: String {
            "OffscreenWebView.\(rawValue).1"
        }
    }

    private static var ruleLists: [Level: WKContentRuleList] = [:]

    public static func apply(_ level: Level, to configuration: WKWebViewConfiguration) async {
        guard let ruleList = await ruleList(for: level) else { return }
        configuration.userContentController.add(ruleList)
    }

    private static func ruleList(for level: Level) async -> WKContentRuleList? {
        if let cached = ruleLists[level] {
            return cached
        }
        guard let store = WKContentRuleListStore.default() else { return nil }
        var ruleList = try? await store.contentRuleList(forIdentifier: level.identifier)
        if ruleList == nil {
            ruleList = try? await store.compileContentRuleList(
                forIdentifier: level.identifier,
                encodedContentRuleList: encodedRules(for: level)
            )
        }
        ruleLists[level] = ruleList
        return ruleList
    }

    private static func encodedRules(for level: Level) -> String {
        let rules: [[String: Any]] = [[
            "trigger": ["url-filter": ".*", "resource-type": level.resourceTypes],
            "action": ["type": "block"]
        ]]
        let data = (try? JSONSerialization.data(withJSONObject: rules)) ?? Data("[]".utf8)
        return String(bytes: data, encoding: .utf8) ?? "[]"
    }
}
