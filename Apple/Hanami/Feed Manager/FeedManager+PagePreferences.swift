import Foundation

public extension FeedManager {

    /// The global setting from before per-page preferences existed. It has no
    /// switch anymore, but pages without their own choice still follow it.
    static let legacyHideViewedContentDefaultsKey = "Articles.HideViewedContent"
    static let pagePreferencesDidChangeNotification = Notification.Name("FeedManager.PagePreferencesDidChange")

    func pageKey(for feed: Feed) -> String {
        ContentPageKey.feed(url: feed.url)
    }

    /// Lists from before list sync get their sync ID when sync first starts,
    /// which for most is the one derived from their name.
    func pageKey(for list: FeedList) -> String {
        ContentPageKey.list(syncID: list.syncID ?? DatabaseManager.preSyncListSyncID(forName: list.name))
    }

    func hidesReadContent(onPage pageKey: String) -> Bool {
        storedHidesReadContent(onPage: pageKey)
    }

    func storedHidesReadContent(onPage pageKey: String) -> Bool {
        pageHidesReadContent[pageKey]
            ?? UserDefaults.standard.bool(forKey: Self.legacyHideViewedContentDefaultsKey)
    }

    func setHidesReadContent(_ hidesReadContent: Bool, onPage pageKey: String) {
        pageHidesReadContent[pageKey] = hidesReadContent
        var pending = pendingPagePreferences
        pending[pageKey] = hidesReadContent
        UserDefaults.standard.set(pending, forKey: Self.pendingPageKey)
        retryPendingPagePreferences()
        NotificationCenter.default.post(name: Self.pagePreferencesDidChangeNotification, object: self)
    }

    private static let pendingPageKey = "Reader.PendingPageVisibility"

    private var pendingPagePreferences: [String: Bool] {
        UserDefaults.standard.dictionary(forKey: Self.pendingPageKey) as? [String: Bool] ?? [:]
    }

    internal func retryPendingPagePreferences() {
        let pending = pendingPagePreferences
        guard !pending.isEmpty else { return }
        do {
            try database.writeBatch {
                for (key, hidden) in pending {
                    try database.saveUserPagePreference(pageKey: key, hidesReadContent: hidden)
                }
            }
            UserDefaults.standard.removeObject(forKey: Self.pendingPageKey)
            CloudSyncEngine.shared.notePagePreferenceChanged()
        } catch {
            guard preferenceRetry == nil else { return }
            preferenceRetry = Task { [weak self] in
                defer { self?.preferenceRetry = nil }
                for delay in [1, 2, 4, 8, 16] {
                    try? await Task.sleep(for: .seconds(delay))
                    guard let self, !self.pendingPagePreferences.isEmpty else { return }
                    self.retryPendingPagePreferences()
                }
            }
        }
    }

    internal nonisolated static func loadPageHidesReadContent(from database: DatabaseManager) throws -> [String: Bool] {
        let preferences = try database.allPagePreferences()
        return Dictionary(
            preferences.map { ($0.pageKey, $0.hidesReadContent) },
            uniquingKeysWith: { _, latest in latest }
        )
    }

    internal func applyLoadedPageHidesReadContent(_ loaded: [String: Bool]) {
        let loaded = loaded.merging(pendingPagePreferences) { _, pending in pending }
        if loaded != pageHidesReadContent {
            pageHidesReadContent = loaded
            NotificationCenter.default.post(name: Self.pagePreferencesDidChangeNotification, object: self)
        }
    }
}
