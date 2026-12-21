import CloudKit
import Foundation

nonisolated extension CloudSyncEngine {

    static func syncWithConflictRecovery(
        send: () async throws -> Void, fetch: () async throws -> Void
    ) async throws {
        do {
            try await send()
        } catch where containsOnlyRecordConflicts(error) {
            // The delegate has already merged server records and queued newer local edits.
            try Task.checkCancellation()
            try await fetch()
            try Task.checkCancellation()
            try await send()
        }
        try await fetch()
    }

    private static func containsOnlyRecordConflicts(_ error: Error) -> Bool {
        guard let cloudError = error as? CKError else { return false }
        if cloudError.code == .serverRecordChanged { return true }
        guard cloudError.code == .partialFailure,
              let failures = cloudError.partialErrorsByItemID, !failures.isEmpty else { return false }
        return failures.values.allSatisfy(containsOnlyRecordConflicts)
    }

    func uploadSnapshot(for syncID: String) -> CKRecord? {
        do {
            return try readUploadSnapshot(for: syncID)
        } catch {
            rememberFailedSaves([syncID])
            log("CloudSyncEngine", "Cannot read upload: \(error)")
            return nil
        }
    }

    func readUploadSnapshot(for syncID: String) throws -> CKRecord? {
        var record: CKRecord?
        try database.writeBatch {
            if Self.isListID(syncID) {
                record = try self.record(forListSyncID: syncID)
            } else if Self.isPagePreferenceID(syncID) {
                record = try self.record(forPagePreferenceSyncID: syncID)
            } else if let feed = try database.feed(bySyncID: syncID) {
                record = try self.record(for: feed)
            }
        }
        return record
    }

    func replayPendingUploads(on engine: CKSyncEngine) throws {
        let saves = try database.pendingUploadIDs() + database.pagePreferenceSyncIDsNeedingSync()
        let deletions = try database.allSyncTombstoneIDs()
        engine.state.add(pendingRecordZoneChanges: saves.map { .saveRecord(Self.recordID(for: $0)) })
        engine.state.add(pendingRecordZoneChanges: deletions.map { .deleteRecord(Self.recordID(for: $0)) })
    }

    // CloudKit may round timestamps. Compare against the exact revision we submitted.
    func rememberRevision(of record: CKRecord) {
        engineLock.withLock {
            submittedRevisions[record.recordID.recordName] = record["userModifiedAt"] as? Date
        }
    }

    func acknowledgeUploads(_ records: [CKRecord], on engine: CKSyncEngine) {
        guard !records.isEmpty else { return }
        let revisions = engineLock.withLock {
            records.map { record in
                let syncID = record.recordID.recordName
                return (syncID, submittedRevisions.removeValue(forKey: syncID) ?? record["userModifiedAt"] as? Date)
            }
        }
        var retry: [CKSyncEngine.PendingRecordZoneChange] = []
        do {
            try database.writeBatch {
                for (syncID, modifiedAt) in revisions {
                    if try database.acknowledgeUpload(syncID: syncID, modifiedAt: modifiedAt) {
                        retry.append(.saveRecord(Self.recordID(for: syncID)))
                    }
                }
            }
            if !retry.isEmpty { engine.state.add(pendingRecordZoneChanges: retry) }
        } catch {
            log("CloudSyncEngine", "Retaining pending uploads after acknowledgement failure: \(error)")
        }
    }
}

nonisolated struct InitialSyncRequest {
    private let defaults: UserDefaults
    private let key = "iCloudSync.PendingInitialUpload"
    private(set) var generation = UUID()
    private(set) var rebuildStatuses: Bool?

    init(defaults: UserDefaults) {
        self.defaults = defaults
        rebuildStatuses = defaults.object(forKey: key) as? Bool
    }

    mutating func begin(rebuildStatuses requested: Bool) -> (generation: UUID, rebuild: Bool) {
        invalidate()
        let rebuild = requested || rebuildStatuses == true
        rebuildStatuses = rebuild
        defaults.set(rebuild, forKey: key)
        return (generation, rebuild)
    }

    mutating func invalidate() {
        generation = UUID()
    }

    mutating func complete(_ identifier: UUID) {
        if generation == identifier { clear() }
    }

    mutating func clear() {
        invalidate()
        rebuildStatuses = nil
        defaults.removeObject(forKey: key)
    }
}
