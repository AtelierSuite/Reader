import Foundation
import Observation

/// Items missing from the saved order (new lists, newly followed feed
/// types) land after the ordered ones, in the order they were offered.
@MainActor
@Observable
public final class TodayQuickAccessPreferences {

    public static let shared = TodayQuickAccessPreferences()

    private struct PendingSave: Codable {
        let settings: TodayQuickAccessSettings
        let changedVisibility: Set<String>
        let orderChanged: Bool?
    }

    private var orderChanged = false
    private var changedVisibility = Set<String>()
    private let database: DatabaseManager
    private let defaults: UserDefaults
    private let pendingKey = "TodayQuickAccess.PendingSettings"
    private let cacheKey = "TodayQuickAccess.LastSavedSettings"
    private var needsRefresh = false
    private var settings = TodayQuickAccessSettings.empty

    public var isCustomized: Bool {
        settings != .empty
    }

    init(database: DatabaseManager = .shared, defaults: UserDefaults = .standard) {
        self.database = database
        self.defaults = defaults
        if let data = defaults.data(forKey: pendingKey),
           let pending = try? PropertyListDecoder().decode(PendingSave.self, from: data) {
            settings = pending.settings
            changedVisibility = pending.changedVisibility
            orderChanged = pending.orderChanged ?? true
            save()
        } else {
            if let data = defaults.data(forKey: cacheKey),
               let cached = try? PropertyListDecoder().decode(TodayQuickAccessSettings.self, from: data) {
                settings = cached
            }
            reload()
        }
    }

    /// Picks up settings from a database restored from an iCloud backup.
    public func reload() {
        orderChanged = false
        changedVisibility.removeAll()
        defaults.removeObject(forKey: pendingKey)
        refreshSettings()
    }

    public func retryIfNeeded() {
        if orderChanged || !changedVisibility.isEmpty { save() }
        if needsRefresh { refreshSettings() }
    }

    private func cacheSettings() {
        defaults.set(try? PropertyListEncoder().encode(settings), forKey: cacheKey)
    }

    func refreshSettings() {
        guard defaults.data(forKey: pendingKey) == nil else {
            needsRefresh = true
            return
        }
        do {
            let loaded = try database.todayQuickAccessSettings()
            needsRefresh = false
            if loaded != settings {
                settings = loaded
                cacheSettings()
            }
        } catch {
            log("QuickAccess", "Cannot load settings: \(error)")
            guard !needsRefresh else { return }
            needsRefresh = true
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(1))
                self?.retryIfNeeded()
            }
        }
    }

    public func ordered(_ items: [TodayQuickAccessItem]) -> [TodayQuickAccessItem] {
        let positions = Dictionary(
            settings.order.enumerated().map { ($0.element, $0.offset) },
            uniquingKeysWith: { first, _ in first }
        )
        let savedItems = items
            .filter { positions[$0.id] != nil }
            .sorted { positions[$0.id, default: .max] < positions[$1.id, default: .max] }
        let unsavedItems = items.filter { positions[$0.id] == nil }
        return savedItems + unsavedItems
    }

    public func visible(_ items: [TodayQuickAccessItem]) -> [TodayQuickAccessItem] {
        ordered(items).filter { !settings.hiddenIDs.contains($0.id) }
    }

    public func isHidden(_ item: TodayQuickAccessItem) -> Bool {
        settings.hiddenIDs.contains(item.id)
    }

    public func setHidden(_ isHidden: Bool, for item: TodayQuickAccessItem) {
        changedVisibility.insert(item.id)
        if isHidden {
            settings.hiddenIDs.insert(item.id)
        } else {
            settings.hiddenIDs.remove(item.id)
        }
        save()
    }

    /// Keeps saved positions for items not in `items` (such as ones a
    /// Focus is filtering out) so they don't drop to the end when they return.
    public func saveOrder(_ items: [TodayQuickAccessItem]) {
        let itemIDs = items.map(\.id)
        let reorderedIDs = Set(itemIDs)
        var remaining = itemIDs[...]
        settings.order = settings.order.map { itemID in
            guard reorderedIDs.contains(itemID), let next = remaining.popFirst() else { return itemID }
            return next
        } + remaining
        orderChanged = true
        save()
    }

    public func reset() {
        changedVisibility.formUnion(settings.hiddenIDs)
        orderChanged = true
        settings = .empty
        save()
    }

    private func save() {
        do {
            try database.saveTodayQuickAccessSettings(settings, changedVisibility: changedVisibility, orderChanged: orderChanged)
            if orderChanged || !changedVisibility.isEmpty {
                orderChanged = false
                changedVisibility.removeAll()
                CloudSyncEngine.shared.notePagePreferenceChanged()
            }
            cacheSettings()
            defaults.removeObject(forKey: pendingKey)
        } catch {
            log("QuickAccess", "Deferring settings save: \(error)")
            let pending = PendingSave(settings: settings, changedVisibility: changedVisibility, orderChanged: orderChanged)
            defaults.set(try? PropertyListEncoder().encode(pending), forKey: pendingKey)
        }
    }
}
