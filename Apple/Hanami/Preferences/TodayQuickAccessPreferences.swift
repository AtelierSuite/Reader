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
    }

    private var changedVisibility = Set<String>()
    private let database: DatabaseManager
    private let defaults: UserDefaults
    private let pendingKey = "TodayQuickAccess.PendingSettings"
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
            save()
        } else {
            reload()
        }
    }

    /// Picks up settings from a database restored from an iCloud backup.
    public func reload() {
        changedVisibility.removeAll()
        defaults.removeObject(forKey: pendingKey)
        refreshVisibility()
    }

    func refreshVisibility() {
        guard defaults.data(forKey: pendingKey) == nil else { return }
        do {
            let loaded = try database.todayQuickAccessSettings()
            if loaded != settings { settings = loaded }
        } catch {
            log("QuickAccess", "Cannot load settings: \(error)")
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
        settings.order = itemIDs + settings.order.filter { !reorderedIDs.contains($0) }
        save()
    }

    public func reset() {
        changedVisibility.formUnion(settings.hiddenIDs)
        settings = .empty
        save()
    }

    private func save() {
        do {
            try database.saveTodayQuickAccessSettings(settings, changedVisibility: changedVisibility)
            if !changedVisibility.isEmpty {
                changedVisibility.removeAll()
                CloudSyncEngine.shared.notePagePreferenceChanged()
            }
            defaults.removeObject(forKey: pendingKey)
        } catch {
            log("QuickAccess", "Deferring settings save: \(error)")
            let pending = PendingSave(settings: settings, changedVisibility: changedVisibility)
            defaults.set(try? PropertyListEncoder().encode(pending), forKey: pendingKey)
        }
    }
}
