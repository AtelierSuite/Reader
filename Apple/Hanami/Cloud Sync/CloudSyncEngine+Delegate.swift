import CloudKit
import Foundation

nonisolated extension CloudSyncEngine: CKSyncEngineDelegate {

    public func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        await withBackgroundActivity(reason: "iCloud sync event") {
            guard self.engine === syncEngine else { return }
            switch event {
            case .stateUpdate(let stateUpdate):
                self.persistEngineState(stateUpdate.stateSerialization)
            case .accountChange(let accountChange):
                self.handleAccountChange(accountChange, syncEngine: syncEngine)
            case .fetchedDatabaseChanges(let changes):
                self.handleFetchedDatabaseChanges(changes, syncEngine: syncEngine)
            case .fetchedRecordZoneChanges(let changes):
                self.receiveChanges(records: changes.modifications.map(\.record),
                                    deletions: changes.deletions.map(\.recordID.recordName))
            case .sentRecordZoneChanges(let sent):
                self.handleSentRecordZoneChanges(sent, syncEngine: syncEngine)
            case .didFetchChanges:
                self.markSynced()
            case .didSendChanges:
                self.markSynced()
                // Drains the next chunk of any dirty-status backlog that was
                // held back by maxItemStatusEnqueuePerPass.
                self.noteItemStatusChanged()
                self.enqueueItemStatusDeletions()
            case .sentDatabaseChanges, .willFetchChanges, .willFetchRecordZoneChanges,
                 .didFetchRecordZoneChanges, .willSendChanges:
                break
            @unknown default:
                break
            }
        }
    }

    public func nextRecordZoneChangeBatch(
        _ context: CKSyncEngine.SendChangesContext,
        syncEngine: CKSyncEngine
    ) async -> CKSyncEngine.RecordZoneChangeBatch? {
        await withBackgroundActivity(reason: "iCloud sync batch") {
            guard self.engine === syncEngine else { return nil }
            let scope = context.options.scope
            let pendingChanges = syncEngine.state.pendingRecordZoneChanges.filter { scope.contains($0) }
            guard let prefetched = try? self.prefetchItemStatuses(for: pendingChanges) else {
                self.requestReplay(on: syncEngine)
                return nil
            }
            return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: pendingChanges) { recordID in
                let record: CKRecord?
                do {
                    if Self.isItemStatusID(recordID.recordName) {
                        record = try self.record(forItemStatusSyncID: recordID.recordName, prefetched: prefetched)
                    } else {
                        record = try self.readUploadSnapshot(for: recordID.recordName)
                    }
                } catch {
                    self.requestReplay(on: syncEngine)
                    log("CloudSyncEngine", "Deferring unreadable upload: \(error)")
                    return nil
                }
                guard let record else {
                    syncEngine.state.remove(pendingRecordZoneChanges: [.saveRecord(recordID)])
                    return nil
                }
                self.rememberRevision(of: record)
                return record
            }
        }
    }

    // MARK: - Account Changes

    private func handleAccountChange(
        _ accountChange: CKSyncEngine.Event.AccountChange,
        syncEngine: CKSyncEngine
    ) {
        switch accountChange.changeType {
        case .signIn:
            queueInitialSync(on: syncEngine, rebuildStatuses: false)
        case .signOut:
            clearSyncMetadata()
        case .switchAccounts:
            clearSyncMetadata()
            queueInitialSync(on: syncEngine, rebuildStatuses: false)
        @unknown default:
            break
        }
    }

    // MARK: - Database (Zone) Changes

    private func handleFetchedDatabaseChanges(
        _ changes: CKSyncEngine.Event.FetchedDatabaseChanges,
        syncEngine: CKSyncEngine
    ) {
        let zoneWasDeleted = changes.deletions.contains { deletion in
            deletion.zoneID.zoneName == Self.zoneName
        }
        if zoneWasDeleted {
            log("CloudSyncEngine", "Feed zone deleted remotely; re-uploading local feeds")
            clearSyncMetadata()
            queueInitialSync(on: syncEngine)
        }
    }

    // MARK: - Sent Changes

    private func handleSentRecordZoneChanges(
        _ sent: CKSyncEngine.Event.SentRecordZoneChanges,
        syncEngine: CKSyncEngine
    ) {
        do {
            try archiveSystemFields(of: sent.savedRecords)
        } catch {
            log("CloudSyncEngine", "Cannot archive saved records: \(error)")
        }
        acknowledgeUploads(sent.savedRecords, on: syncEngine)
        forgetFailedSaves(sent.savedRecords.map(\.recordID.recordName))
        let deletedSyncIDs = sent.deletedRecordIDs.map(\.recordName)
        forgetFailedSaves(deletedSyncIDs)
        try? database.removeSyncTombstones(syncIDs: deletedSyncIDs)
        database.removeSyncEngineStateData(forKeys: deletedSyncIDs.map { Self.archivedRecordKeyPrefix + $0 })
        for failedSave in sent.failedRecordSaves {
            handleFailedRecordSave(failedSave, syncEngine: syncEngine)
        }
        for (recordID, error) in sent.failedRecordDeletes {
            log("CloudSyncEngine", "Failed to delete record \(recordID.recordName): \(error.localizedDescription)")
            if error.code == .unknownItem {
                try? database.removeSyncTombstone(syncID: recordID.recordName)
            } else if Self.isItemStatusID(recordID.recordName) {
                _ = engineLock.withLock { deferredDeletionIDs.insert(recordID.recordName) }
            }
        }
    }

    private func handleFailedRecordSave(
        _ failedSave: CKSyncEngine.Event.SentRecordZoneChanges.FailedRecordSave,
        syncEngine: CKSyncEngine
    ) {
        let recordID = failedSave.record.recordID
        engineLock.withLock { submittedRevisions[recordID.recordName] = nil }
        guard let deleted = try? database.readHasSyncTombstone(syncID: recordID.recordName) else {
            syncEngine.state.add(pendingRecordZoneChanges: [.saveRecord(recordID)])
            return
        }
        if deleted {
            syncEngine.state.add(pendingRecordZoneChanges: [.deleteRecord(recordID)])
            return
        }
        switch failedSave.error.code {
        case .serverRecordChanged:
            guard let serverRecord = failedSave.error.serverRecord else { return }
            resolveConflict(recordID: recordID, serverRecord: serverRecord, syncEngine: syncEngine)
        case .zoneNotFound:
            syncEngine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneName: Self.zoneName))])
            syncEngine.state.add(pendingRecordZoneChanges: [.saveRecord(recordID)])
        case .unknownItem:
            // The record vanished server-side; drop the stale change tag and re-create it.
            database.setSyncEngineStateData(nil, forKey: Self.archivedRecordKeyPrefix + recordID.recordName)
            syncEngine.state.add(pendingRecordZoneChanges: [.saveRecord(recordID)])
        default:
            log("CloudSyncEngine", "Failed to save record \(recordID.recordName): \(failedSave.error.localizedDescription)")
            if Self.isItemStatusID(recordID.recordName) {
                _ = engineLock.withLock { deferredStatusIDs.insert(recordID.recordName) }
            } else if !rememberFailedSaves([recordID.recordName]) {
                syncEngine.state.add(pendingRecordZoneChanges: [.saveRecord(recordID)])
            }
        }
    }

    /// Adopts the server's change tag either way; the side with the newer
    /// user edit supplies the field values.
    private func resolveConflict(
        recordID: CKRecord.ID,
        serverRecord: CKRecord,
        syncEngine: CKSyncEngine
    ) {
        let syncID = recordID.recordName
        let serverModifiedAt = serverRecord["userModifiedAt"] as? Date ?? .distantPast
        let localModifiedAt: Date?
        do {
            if Self.isItemStatusID(syncID) {
                localModifiedAt = try database.itemStatus(byStatusSyncID: syncID)
                    .map { Date(timeIntervalSince1970: $0.modifiedAt) }
            } else if Self.isPagePreferenceID(syncID) {
                localModifiedAt = try database.pagePreference(bySyncID: syncID)?.userModifiedAt
            } else if Self.isListID(syncID) {
                let awaitsFirstSync = try database.readLocalListID(bySyncID: syncID)
                    .map { try database.readListAwaitsFirstSync(listID: $0) } ?? false
                localModifiedAt = awaitsFirstSync ? nil : try database.readListUserModifiedAt(syncID: syncID)
            } else {
                localModifiedAt = try database.readFeedUserModifiedAt(syncID: syncID)
            }
        } catch {
            syncEngine.state.add(pendingRecordZoneChanges: [.saveRecord(recordID)])
            return
        }
        archiveSystemFields(of: serverRecord)
        if let localModifiedAt, localModifiedAt > serverModifiedAt {
            syncEngine.state.add(pendingRecordZoneChanges: [.saveRecord(recordID)])
        } else {
            receiveChanges(records: [serverRecord], deletions: [])
        }
    }
}
