import Foundation
@preconcurrency import SQLite

public nonisolated struct TodayQuickAccessSettings: Sendable, Equatable, Codable {
    public var order: [String]
    public var hiddenIDs: Set<String>

    public static let empty = TodayQuickAccessSettings(order: [], hiddenIDs: [])
}

public nonisolated extension DatabaseManager {

    var todayQuickAccess: Table { Table("today_quick_access") }
    var todayQuickAccessItemID: SQLite.Expression<String> { SQLite.Expression<String>("item_id") }
    var todayQuickAccessSortOrder: SQLite.Expression<Int?> { SQLite.Expression<Int?>("sort_order") }
    var todayQuickAccessIsHidden: SQLite.Expression<Bool> { SQLite.Expression<Bool>("is_hidden") }

    func createTodayQuickAccessTable() throws {
        try database.run(todayQuickAccess.create(ifNotExists: true) { table in
            table.column(todayQuickAccessItemID, primaryKey: true)
            table.column(todayQuickAccessSortOrder)
            table.column(todayQuickAccessIsHidden, defaultValue: false)
        })
    }

    func todayQuickAccessSettings() throws -> TodayQuickAccessSettings {
        var orderedIDs: [(id: String, sortOrder: Int)] = []
        var hiddenIDs = Set<String>()
        for row in try database.rows(todayQuickAccess) {
            let itemID = row[todayQuickAccessItemID]
            if let sortOrder = row[todayQuickAccessSortOrder] {
                orderedIDs.append((itemID, sortOrder))
            }
            if row[todayQuickAccessIsHidden] {
                hiddenIDs.insert(itemID)
            }
        }
        for preference in try allPagePreferences() where preference.pageKey.hasPrefix(Self.quickAccessPrefix) {
            var itemID = String(preference.pageKey.dropFirst(Self.quickAccessPrefix.count))
            if itemID.hasPrefix(Self.listSyncIDPrefix) {
                guard let localID = localListID(bySyncID: itemID) else { continue }
                itemID = TodayQuickAccessItem.list(localID).id
            }
            if preference.hidesReadContent {
                hiddenIDs.insert(itemID)
            } else {
                hiddenIDs.remove(itemID)
            }
        }
        let order = orderedIDs.sorted { $0.sortOrder < $1.sortOrder }.map(\.id)
        return TodayQuickAccessSettings(order: order, hiddenIDs: hiddenIDs)
    }

    private static let quickAccessPrefix = "quickAccess.hidden."

    private func visibilityKey(for itemID: String) -> String? {
        guard itemID.hasPrefix(Self.listSyncIDPrefix) else { return Self.quickAccessPrefix + itemID }
        guard let localID = Int64(itemID.dropFirst(Self.listSyncIDPrefix.count)),
              let syncID = listSyncID(forListID: localID) else { return nil }
        return Self.quickAccessPrefix + syncID
    }

    func backfillQuickAccessVisibility() throws {
        try database.transaction {
            for row in try database.rows(todayQuickAccess.filter(todayQuickAccessIsHidden == true)) {
                guard let key = visibilityKey(for: row[todayQuickAccessItemID]) else { continue }
                // Undated legacy hides must lose to any explicit visibility change.
                try database.run(pagePreferences.insert(
                    or: .ignore,
                    pagePreferenceKey <- key,
                    pagePreferenceSyncID <- Self.pagePreferenceSyncID(forPageKey: key),
                    pagePreferenceHidesReadContent <- true,
                    pagePreferenceUserModifiedAt <- 1,
                    pagePreferenceNeedsSync <- true
                ))
            }
        }
    }

    func saveTodayQuickAccessSettings(
        _ settings: TodayQuickAccessSettings, changedVisibility: Set<String> = []
    ) throws {
        let sortOrders = Dictionary(
            settings.order.enumerated().map { ($0.element, $0.offset) },
            uniquingKeysWith: { first, _ in first }
        )
        let itemIDs = Set(sortOrders.keys).union(settings.hiddenIDs)
        try database.transaction {
            for itemID in changedVisibility {
                guard let key = visibilityKey(for: itemID) else { continue }
                try saveUserPagePreference(pageKey: key, hidesReadContent: settings.hiddenIDs.contains(itemID))
            }
            try database.run(todayQuickAccess.delete())
            for itemID in itemIDs {
                try database.run(todayQuickAccess.insert(
                    todayQuickAccessItemID <- itemID,
                    todayQuickAccessSortOrder <- sortOrders[itemID],
                    todayQuickAccessIsHidden <- settings.hiddenIDs.contains(itemID)
                ))
            }
        }
    }
}
