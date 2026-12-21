import CloudKit
import Foundation

nonisolated extension CloudSyncEngine {

    static let pagePreferenceRecordType = "PagePreference"
    static let didCatchUpPagePreferencesKey = "iCloudSync.DidCatchUpPagePreferences"

    static func isPagePreferenceID(_ recordName: String) -> Bool {
        recordName.hasPrefix(DatabaseManager.pagePreferenceSyncIDPrefix)
    }

    // MARK: - Local → CKRecord

    func record(forPagePreferenceSyncID syncID: String) throws -> CKRecord? {
        guard let preference = try database.pagePreference(bySyncID: syncID) else { return nil }
        let record = try archivedRecord(syncID: syncID)
            ?? CKRecord(recordType: Self.pagePreferenceRecordType, recordID: Self.recordID(for: syncID))
        record["pageKey"] = preference.pageKey
        if let order = preference.quickAccessOrder {
            record["quickAccessOrder"] = order
        }
        record["hidesReadContent"] = preference.hidesReadContent
        record["userModifiedAt"] = preference.userModifiedAt
        return record
    }

    // MARK: - CKRecord → Local

    func applyFetchedPagePreference(_ record: CKRecord) throws {
        guard let pageKey = record["pageKey"] as? String, !pageKey.isEmpty else { return }
        let order = record["quickAccessOrder"] as? [String]
        guard pageKey != DatabaseManager.quickAccessOrderKey || order != nil else { return }
        let synced = PagePreference(
            pageKey: pageKey,
            hidesReadContent: record["hidesReadContent"] as? Bool ?? false,
            userModifiedAt: record["userModifiedAt"] as? Date ?? .distantPast,
            quickAccessOrder: order
        )
        try database.applySyncedPagePreference(synced)
    }

    // MARK: - Change Notifications

    public func notePagePreferenceChanged() {
        enqueuePagePreferencesNeedingSync()
    }

    /// Changes made while the engine was off or still starting stay marked
    /// in SQLite and are picked up here when it starts.
    func enqueuePagePreferencesNeedingSync() {
        guard let engine else { return }
        let syncIDs = (try? database.pagePreferenceSyncIDsNeedingSync()) ?? []
        guard !syncIDs.isEmpty else { return }
        engine.state.add(pendingRecordZoneChanges: syncIDs.map { .saveRecord(Self.recordID(for: $0)) })
    }

    // MARK: - Upgrades

    /// Older versions fetched PagePreference records and dropped them while
    /// advancing the change token, so they'd never arrive again.
    func catchUpPagePreferencesIfNeeded(startedFresh: Bool) {
        guard !UserDefaults.standard.bool(forKey: Self.didCatchUpPagePreferencesKey) else { return }
        if startedFresh {
            UserDefaults.standard.set(true, forKey: Self.didCatchUpPagePreferencesKey)
            return
        }
        Task.detached(priority: .utility) { [weak self] in
            await self?.catchUpPagePreferences()
        }
    }

    private func catchUpPagePreferences() async {
        guard let engine else { return }
        guard let records = await fetchAllRecords(
            ofType: Self.pagePreferenceRecordType,
            desiredKeys: ["pageKey", "hidesReadContent", "userModifiedAt", "quickAccessOrder"]
        ) else { return }
        guard await withBackgroundActivity(reason: "cloud-sync-catchup", {
            guard self.engine === engine else { return false }
            return self.receiveChanges(records: records, deletions: [])
        }) else { return }
        UserDefaults.standard.set(true, forKey: Self.didCatchUpPagePreferencesKey)
    }
}
