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
        let connection = readDatabase
        var settings = TodayQuickAccessSettings.empty
        try connection.transaction {
            settings = try readQuickAccessSettings(from: connection)
        }
        return settings
    }

    private func readQuickAccessSettings(from connection: Connection) throws -> TodayQuickAccessSettings {
        var orderedIDs: [(id: String, sortOrder: Int)] = []
        var hiddenIDs = Set<String>()
        for row in try connection.rows(todayQuickAccess) {
            let itemID = row[todayQuickAccessItemID]
            if let sortOrder = row[todayQuickAccessSortOrder] {
                orderedIDs.append((itemID, sortOrder))
            }
            if row[todayQuickAccessIsHidden] {
                hiddenIDs.insert(itemID)
            }
        }
        let query = pagePreferences.filter(pagePreferenceKey.like("quickAccess.%"))
        let preferences = try connection.rows(query).map(rowToPagePreference)
        var localIDs: [String: Int64]?
        func localID(for syncID: String) throws -> Int64? {
            if let localIDs { return localIDs[syncID] }
            var mapping = [String: Int64]()
            for row in try connection.rows(lists.select(listID, listSyncID)) {
                if let key = row[listSyncID] { mapping[key] = row[listID] }
            }
            localIDs = mapping
            return mapping[syncID]
        }

        for preference in preferences where preference.pageKey.hasPrefix(Self.quickAccessPrefix) {
            var itemID = String(preference.pageKey.dropFirst(Self.quickAccessPrefix.count))
            if itemID.hasPrefix(Self.listSyncIDPrefix) {
                guard let localID = try localID(for: itemID) else { continue }
                itemID = TodayQuickAccessItem.list(localID).id
            }
            if preference.hidesReadContent {
                hiddenIDs.insert(itemID)
            } else {
                hiddenIDs.remove(itemID)
            }
        }
        if let synced = preferences.first(where: { $0.pageKey == Self.quickAccessOrderKey })?.quickAccessOrder {
            let order = try synced.map { itemID in
                guard itemID.hasPrefix(Self.listSyncIDPrefix) else { return itemID }
                guard let localID = try localID(for: itemID) else { return "pending." + itemID }
                return TodayQuickAccessItem.list(localID).id
            }
            return TodayQuickAccessSettings(order: order, hiddenIDs: hiddenIDs)
        }
        let order = orderedIDs.sorted { $0.sortOrder < $1.sortOrder }.map(\.id)
        return TodayQuickAccessSettings(order: order, hiddenIDs: hiddenIDs)
    }

    private static let quickAccessPrefix = "quickAccess.hidden."

    private func visibilityKey(for itemID: String) throws -> String? {
        try sharedItemID(itemID).map { Self.quickAccessPrefix + $0 }
    }

    private func sharedItemID(_ itemID: String) throws -> String? {
        if itemID.hasPrefix("pending.list.") { return String(itemID.dropFirst("pending.".count)) }
        guard itemID.hasPrefix(Self.listSyncIDPrefix) else { return itemID }
        guard let localID = Int64(itemID.dropFirst(Self.listSyncIDPrefix.count)),
              let syncID = try readListSyncID(forListID: localID) else { return nil }
        return syncID
    }

    private func saveQuickAccessOrder(_ order: [String], modifiedAt: Date) throws {
        let preference = PagePreference(
            pageKey: Self.quickAccessOrderKey, hidesReadContent: false, userModifiedAt: modifiedAt,
            quickAccessOrder: try order.compactMap(sharedItemID)
        )
        try upsertPagePreference(preference, needsSync: true)
    }

    func backfillQuickAccessSettings() throws {
        try database.joinableTransaction {
            let orderID = Self.pagePreferenceSyncID(forPageKey: Self.quickAccessOrderKey)
            if try pagePreference(bySyncID: orderID) == nil {
                let order = try readQuickAccessSettings(from: database).order
                if !order.isEmpty {
                    try saveQuickAccessOrder(order, modifiedAt: Date(timeIntervalSince1970: 1))
                }
            }
            for row in try database.rows(todayQuickAccess.filter(todayQuickAccessIsHidden == true)) {
                guard let key = try visibilityKey(for: row[todayQuickAccessItemID]) else { continue }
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

    internal func mergeQuickAccessEdits(
        _ edits: TodayQuickAccessSettings, visibility: Set<String>, orderChanged: Bool, reset: Bool
    ) throws -> TodayQuickAccessSettings {
        var merged = TodayQuickAccessSettings.empty
        try database.joinableTransaction {
            merged = try readQuickAccessSettings(from: database)
            let changed = reset ? visibility.union(merged.hiddenIDs) : visibility
            merged.hiddenIDs.subtract(changed)
            merged.hiddenIDs.formUnion(edits.hiddenIDs.intersection(changed))
            if reset { merged.order = [] }
            if orderChanged {
                let moved = Set(edits.order)
                var remaining = edits.order[...]
                merged.order = merged.order.map { item in
                    guard moved.contains(item), let next = remaining.popFirst() else { return item }
                    return next
                } + remaining
            }
            try saveTodayQuickAccessSettings(merged, changedVisibility: changed, orderChanged: orderChanged)
        }
        return merged
    }

    func saveTodayQuickAccessSettings(
        _ settings: TodayQuickAccessSettings, changedVisibility: Set<String> = [], orderChanged: Bool = false
    ) throws {
        let sortOrders = Dictionary(
            settings.order.enumerated().map { ($0.element, $0.offset) },
            uniquingKeysWith: { first, _ in first }
        )
        let itemIDs = Set(sortOrders.keys).union(settings.hiddenIDs)
        try database.joinableTransaction {
            if orderChanged { try saveQuickAccessOrder(settings.order, modifiedAt: Date()) }
            for itemID in changedVisibility {
                guard let key = try visibilityKey(for: itemID) else { continue }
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
