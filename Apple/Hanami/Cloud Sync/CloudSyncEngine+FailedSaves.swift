import CloudKit
import Foundation

nonisolated extension CloudSyncEngine {

    static let failedSavesKey = "failedSaves"
    static let didRequeueFeedsAfterSchemaFixKey = "iCloudSync.DidRequeueFeedsAfterSchemaFix"
    static let maxRememberedFailedSaves = 10_000
    private static let failedSavesLock = NSLock()

    // The engine drops a save once it fails for good (e.g. a schema the
    // server rejects), so failures are kept here and retried on every start.
    @discardableResult
    func rememberFailedSaves(_ recordNames: [String]) -> Bool {
        guard !recordNames.isEmpty else { return true }
        Self.failedSavesLock.lock()
        defer { Self.failedSavesLock.unlock() }
        guard var names = try? loadFailedSaves() else { return false }
        names.formUnion(recordNames)
        guard names.count <= Self.maxRememberedFailedSaves else {
            return (try? database.deferUploads(recordNames)) != nil
        }
        return (try? storeFailedSaves(names)) != nil
    }

    func forgetFailedSaves(_ recordNames: [String]) {
        guard !recordNames.isEmpty else { return }
        Self.failedSavesLock.lock()
        defer { Self.failedSavesLock.unlock() }
        guard var names = try? loadFailedSaves() else { return }
        guard !names.isEmpty else { return }
        let before = names.count
        names.subtract(recordNames)
        if names.count != before {
            try? storeFailedSaves(names)
        }
    }

    func retryFailedSaves(on engine: CKSyncEngine) throws {
        let names = try Self.failedSavesLock.withLock { try loadFailedSaves() }
        guard !names.isEmpty else { return }
        let saves = try names.filter { try !database.readHasSyncTombstone(syncID: $0) }
        engine.state.add(pendingRecordZoneChanges: saves.map { .saveRecord(Self.recordID(for: $0)) })
        log("CloudSyncEngine", "Retrying \(saves.count) previously failed saves")
    }

    // Feed saves failed before the Feed schema reached production and were
    // dropped, so every feed is sent once more.
    func requeueFeedsAfterSchemaFixIfNeeded(on engine: CKSyncEngine, startedFresh: Bool) {
        guard !UserDefaults.standard.bool(forKey: Self.didRequeueFeedsAfterSchemaFixKey) else { return }
        guard let feedSyncIDs = startedFresh ? [] : try? database.allFeedSyncIDs() else { return }
        UserDefaults.standard.set(true, forKey: Self.didRequeueFeedsAfterSchemaFixKey)
        guard !feedSyncIDs.isEmpty else { return }
        engine.state.add(pendingRecordZoneChanges: feedSyncIDs.map { .saveRecord(Self.recordID(for: $0)) })
        log("CloudSyncEngine", "Requeued \(feedSyncIDs.count) feeds after the schema fix")
    }

    private func loadFailedSaves() throws -> Set<String> {
        guard let data = try database.readSyncEngineStateData(forKey: Self.failedSavesKey) else { return [] }
        do {
            return Set(try JSONDecoder().decode([String].self, from: data))
        } catch is DecodingError {
            try database.setSyncEngineStateData([
                (key: Self.failedSavesKey + ".corrupt", data: data),
                (key: Self.failedSavesKey, data: Data("[]".utf8))
            ])
            log("CloudSyncEngine", "Archived unreadable failed saves")
            return []
        }
    }

    private func storeFailedSaves(_ names: Set<String>) throws {
        let data = try JSONEncoder().encode(Array(names))
        try database.setSyncEngineStateData([(key: Self.failedSavesKey, data: data)])
    }
}
