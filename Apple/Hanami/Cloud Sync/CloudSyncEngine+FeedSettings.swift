import CloudKit
import Foundation

nonisolated extension CloudSyncEngine {

    static let didUploadFeedSettingsKey = "iCloudSync.DidUploadFeedSettings"

    /// Settings made before they synced only reach other devices when the
    /// feed is next edited, so feeds with any are stamped and sent once.
    func uploadCustomizedFeedSettingsIfNeeded(on engine: CKSyncEngine) {
        guard !UserDefaults.standard.bool(forKey: Self.didUploadFeedSettingsKey) else { return }
        let now = Date()
        var recordIDs: [CKRecord.ID] = []
        do {
            for feed in try database.allFeeds() {
                guard let syncID = feed.syncID,
                      try FeedSyncedSettings.load(feedID: feed.id, database: database).hasCustomization else { continue }
                try database.setFeedUserModifiedAt(feedID: feed.id, date: now)
                recordIDs.append(Self.recordID(for: syncID))
            }
        } catch {
            log("CloudSyncEngine", "Deferring feed settings migration: \(error)")
            return
        }
        if !recordIDs.isEmpty {
            engine.state.add(pendingRecordZoneChanges: recordIDs.map { .saveRecord($0) })
        }
        UserDefaults.standard.set(true, forKey: Self.didUploadFeedSettingsKey)
        log("CloudSyncEngine", "Enqueued \(recordIDs.count) feeds with custom settings")
    }
}
