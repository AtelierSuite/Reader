import CloudKit
import Foundation

nonisolated extension CloudSyncEngine {

    static let failedSavesKey = "failedSaves"
    static let didRequeueFeedsAfterSchemaFixKey = "iCloudSync.DidRequeueFeedsAfterSchemaFix"
    static let maxRememberedFailedSaves = 10_000
    private static let failedSavesLock = NSLock()

    // The engine drops a save once it fails for good (e.g. a schema the
    // server rejects), so failures are kept here and retried on every start.
    func rememberFailedSaves(_ recordNames: [String]) {
        guard !recordNames.isEmpty else { return }
        Self.failedSavesLock.lock()
        defer { Self.failedSavesLock.unlock() }
        var names = loadFailedSaves()
        names.formUnion(recordNames)
        guard names.count <= Self.maxRememberedFailedSaves else {
            log("CloudSyncEngine", "Failed save list full; not remembering \(recordNames.count) more")
            return
        }
        storeFailedSaves(names)
    }

    func forgetFailedSaves(_ recordNames: [String]) {
        guard !recordNames.isEmpty else { return }
        Self.failedSavesLock.lock()
        defer { Self.failedSavesLock.unlock() }
        var names = loadFailedSaves()
        guard !names.isEmpty else { return }
        let before = names.count
        names.subtract(recordNames)
        if names.count != before {
            storeFailedSaves(names)
        }
    }

    func retryFailedSaves(on engine: CKSyncEngine) {
        Self.failedSavesLock.lock()
        let names = loadFailedSaves()
        Self.failedSavesLock.unlock()
        guard !names.isEmpty else { return }
        let saves = names.filter { !database.hasSyncTombstone(syncID: $0) }
        engine.state.add(pendingRecordZoneChanges: saves.map { .saveRecord(Self.recordID(for: $0)) })
        log("CloudSyncEngine", "Retrying \(saves.count) previously failed saves")
    }

    // Feed saves failed before the Feed schema reached production and were
    // dropped, so every feed is sent once more.
    func requeueFeedsAfterSchemaFixIfNeeded(on engine: CKSyncEngine, startedFresh: Bool) {
        guard !UserDefaults.standard.bool(forKey: Self.didRequeueFeedsAfterSchemaFixKey) else { return }
        UserDefaults.standard.set(true, forKey: Self.didRequeueFeedsAfterSchemaFixKey)
        guard !startedFresh else { return }
        let feedSyncIDs = (try? database.allFeedSyncIDs()) ?? []
        guard !feedSyncIDs.isEmpty else { return }
        engine.state.add(pendingRecordZoneChanges: feedSyncIDs.map { .saveRecord(Self.recordID(for: $0)) })
        log("CloudSyncEngine", "Requeued \(feedSyncIDs.count) feeds after the schema fix")
    }

    private func loadFailedSaves() -> Set<String> {
        guard let data = database.syncEngineStateData(forKey: Self.failedSavesKey),
              let names = try? JSONDecoder().decode([String].self, from: data) else { return [] }
        return Set(names)
    }

    private func storeFailedSaves(_ names: Set<String>) {
        let data = names.isEmpty ? nil : try? JSONEncoder().encode(Array(names))
        database.setSyncEngineStateData(data, forKey: Self.failedSavesKey)
    }
}
