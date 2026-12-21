import CloudKit
import CryptoKit
import Foundation

public nonisolated final class CloudSyncEngine: @unchecked Sendable {

    public static let shared = CloudSyncEngine()

    public static let enabledDefaultsKey = "iCloudSync.Enabled"
    public static let lastSyncedAtDefaultsKey = "iCloudSync.LastSyncedAt"
    public static let didMigrateItemStatusesKey = "iCloudSync.DidMigrateItemStatuses"
    public static let didCatchUpListsKey = "iCloudSync.DidCatchUpLists"

    static let containerIdentifier = "iCloud.com.tsubuzaki.SakuraRSS"
    static let zoneName = "SakuraFeeds"
    static let feedRecordType = "Feed"
    static let itemStatusRecordType = "ItemStatus"
    static let itemStatusIDPrefix = "status."
    static let listRecordType = "List"
    static let engineStateKey = "engineState"
    static let archivedRecordKeyPrefix = "record."

    static var zoneID: CKRecordZone.ID {
        CKRecordZone.ID(zoneName: zoneName, ownerName: CKCurrentUserDefaultName)
    }

    let database: DatabaseManager
    let downloadLock = NSLock()
    var checkpointBlocked = false

    init(database: DatabaseManager = .shared) {
        self.database = database
    }

    private var remoteChangesAppliedHandler: (@Sendable (_ insertedNewFeeds: Bool) -> Void)?
    private var remoteFeedDeletedHandler: (@Sendable (Feed, [Int64]) -> Void)?

    public var onRemoteChangesApplied: (@Sendable (_ insertedNewFeeds: Bool) -> Void)? {
        get { engineLock.withLock { remoteChangesAppliedHandler } }
        set { engineLock.withLock { remoteChangesAppliedHandler = newValue } }
    }

    public var onRemoteFeedDeleted: (@Sendable (Feed, [Int64]) -> Void)? {
        get { engineLock.withLock { remoteFeedDeletedHandler } }
        set { engineLock.withLock { remoteFeedDeletedHandler = newValue } }
    }

    /// Caps how many pending status uploads sit in the engine's state at
    /// once. CKSyncEngine persists pending record IDs in its state
    /// serialization and replays them with NSKeyedUnarchiver in init;
    /// enqueueing an unbounded migration backlog (every read article
    /// ever) made that state take 10+ seconds to decode and watchdog-
    /// killed the app at scene creation. The remainder stays dirty in
    /// SQLite and drains chunk by chunk after each successful send.
    static let maxItemStatusEnqueuePerPass = 1000

    let engineLock = NSLock()
    var submittedRevisions: [String: Date] = [:]
    var deferredStatusIDs: Set<String> = []
    var deferredDeletionIDs: Set<String> = []
    private var underlyingEngine: CKSyncEngine?
    private var itemStatusEnqueueScheduled = false
    private var startupID: UUID?
    private var needsReplay = false
    private var initialSync = InitialSyncRequest(defaults: .standard)
    private let statusQueueLock = NSLock()
    private var statusRetryCount = 0

    var engine: CKSyncEngine? {
        engineLock.lock()
        defer { engineLock.unlock() }
        return underlyingEngine
    }

    public static var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: enabledDefaultsKey)
    }

    // MARK: - Lifecycle

    public func resumeIfNeeded() {
        guard Self.isEnabled, onRemoteChangesApplied != nil else { return }
        guard let engine else {
            start()
            return
        }
        guard engineLock.withLock({
            guard underlyingEngine === engine, needsReplay || initialSync.rebuildStatuses != nil else { return false }
            needsReplay = false
            return true
        }) else { return }
        Task.detached(priority: .utility) { [weak self] in
            guard let self else { return }
            await withBackgroundActivity(reason: "iCloud sync recovery") {
                guard self.engine === engine else { return }
                if let rebuild = self.engineLock.withLock({ self.initialSync.rebuildStatuses }) {
                    self.queueInitialSync(on: engine, rebuildStatuses: rebuild)
                }
                if !self.migrateItemStatusesIfNeeded() { self.requestReplay(on: engine) }
                self.replayLibraryChanges(on: engine)
                self.enqueueDirtyItemStatuses()
                self.enqueueItemStatusDeletions()
                guard self.engine === engine, !engine.state.pendingRecordZoneChanges.isEmpty else { return }
                do {
                    try await engine.sendChanges()
                } catch {
                    self.requestReplay(on: engine)
                }
            }
        }
    }

    public func startIfEnabled() {
        guard Self.isEnabled else { return }
        start()
    }

    public func setEnabled(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: Self.enabledDefaultsKey)
        if enabled {
            start()
        } else {
            stop(clearingSyncMetadata: false)
        }
    }

    public func resetAfterRestore() {
        engineLock.lock()
        let wasRunning = underlyingEngine != nil || startupID != nil
        engineLock.unlock()
        stop(clearingSyncMetadata: true)
        if wasRunning || Self.isEnabled {
            start()
        }
    }

    private func start() {
        guard CloudKitEntitlement.isAvailable else { return }
        engineLock.lock()
        guard underlyingEngine == nil, startupID == nil else {
            engineLock.unlock()
            return
        }
        let identifier = UUID()
        startupID = identifier
        engineLock.unlock()
        Task.detached(priority: .utility) { [weak self] in
            guard let self else { return }
            for delay in [0, 1, 2, 4, 8, 16] {
                if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
                guard self.engineLock.withLock({ self.startupID == identifier }) else { return }
                do {
                    try await withBackgroundActivity(reason: "iCloud sync startup") {
                        try self.createAndStartEngine(identifier: identifier)
                    }
                    return
                } catch {
                    log("CloudSyncEngine", "Cannot load sync state: \(error)")
                }
            }
            self.engineLock.withLock {
                if self.startupID == identifier { self.startupID = nil }
            }
        }
    }

    /// CKSyncEngine.init synchronously replays its persisted state
    /// (pending record changes) with NSKeyedUnarchiver; with a large
    /// upload backlog this takes seconds and watchdog-kills the app if
    /// it runs during scene creation, so the engine is always created
    /// off the main thread.
    private func createAndStartEngine(identifier: UUID) throws {
        let stateSerialization = try loadEngineState()
        let request = engineLock.withLock { initialSync }
        let rebuild = stateSerialization == nil ? true : request.rebuildStatuses
        let initialChanges = try rebuild.map { try initialChanges(rebuildStatuses: $0) }
        let container = CKContainer(identifier: Self.containerIdentifier)
        let configuration = CKSyncEngine.Configuration(
            database: container.privateCloudDatabase,
            stateSerialization: stateSerialization,
            delegate: self
        )
        let newEngine = CKSyncEngine(configuration)
        engineLock.lock()
        let shouldInstall = startupID == identifier && underlyingEngine == nil
        if shouldInstall {
            underlyingEngine = newEngine
            startupID = nil
        }
        engineLock.unlock()
        guard shouldInstall else {
            log("CloudSyncEngine", "Discarded engine; stop() raced the startup")
            return
        }
        let replayed = replayDownloads()
        if let initialChanges, engineLock.withLock({ initialSync.generation == request.generation }) {
            enqueueInitialChanges(initialChanges, on: newEngine)
            engineLock.withLock {
                initialSync.complete(request.generation)
            }
        }
        enqueueUnsyncedLists(on: newEngine)
        uploadCustomizedFeedSettingsIfNeeded(on: newEngine)
        catchUpListsIfNeeded(startedFresh: stateSerialization == nil)
        catchUpPagePreferencesIfNeeded(startedFresh: stateSerialization == nil)
        requeueFeedsAfterSchemaFixIfNeeded(on: newEngine, startedFresh: stateSerialization == nil)
        replayLibraryChanges(on: newEngine, downloaded: replayed)
        if !migrateItemStatusesIfNeeded() { requestReplay(on: newEngine) }
        enqueueDirtyItemStatuses()
        enqueueItemStatusDeletions()
        log("CloudSyncEngine", "Started (fresh state: \(stateSerialization == nil))")
    }

    private func replayLibraryChanges(on engine: CKSyncEngine, downloaded: Bool? = nil) {
        var failed = !(downloaded ?? replayDownloads())
        do {
            try retryFailedSaves(on: engine)
        } catch {
            failed = true
        }
        do {
            try database.backfillQuickAccessSettings()
        } catch {
            failed = true
        }
        do {
            try replayPendingUploads(on: engine)
        } catch {
            failed = true
        }
        engineLock.withLock {
            if failed, underlyingEngine === engine { needsReplay = true }
        }
    }

    func stop(clearingSyncMetadata: Bool) {
        engineLock.lock()
        underlyingEngine = nil
        needsReplay = false
        initialSync.invalidate()
        submittedRevisions.removeAll()
        deferredStatusIDs.removeAll()
        deferredDeletionIDs.removeAll()
        itemStatusEnqueueScheduled = false
        startupID = nil
        engineLock.unlock()
        if clearingSyncMetadata {
            clearSyncMetadata()
        }
        log("CloudSyncEngine", "Stopped (cleared metadata: \(clearingSyncMetadata))")
    }

    private func initialChanges(rebuildStatuses: Bool) throws -> [CKSyncEngine.PendingRecordZoneChange] {
        _ = try database.backfillFeedSyncIDs()
        _ = try database.backfillListSyncIDs()
        let saves = try database.allFeedSyncIDs() + database.allListSyncIDs() + database.allPagePreferenceSyncIDs()
        let deletions = try database.allSyncTombstoneIDs()
        if rebuildStatuses {
            try database.migrateItemStatusesForSync()
            UserDefaults.standard.set(true, forKey: Self.didMigrateItemStatusesKey)
        }
        return saves.map { .saveRecord(Self.recordID(for: $0)) }
            + deletions.map { .deleteRecord(Self.recordID(for: $0)) }
    }

    func requestReplay(on engine: CKSyncEngine) {
        engineLock.withLock {
            if underlyingEngine === engine { needsReplay = true }
        }
    }

    func queueInitialSync(on engine: CKSyncEngine, rebuildStatuses: Bool = true) {
        guard let request = engineLock.withLock({
            underlyingEngine === engine ? initialSync.begin(rebuildStatuses: rebuildStatuses) : nil
        }) else { return }

        @Sendable func prepare() throws -> [CKSyncEngine.PendingRecordZoneChange] {
            guard self.engineLock.withLock({ self.initialSync.generation == request.generation }) else {
                throw CancellationError()
            }
            return try self.initialChanges(rebuildStatuses: request.rebuild)
        }

        @Sendable func finish(_ changes: [CKSyncEngine.PendingRecordZoneChange]) {
            guard self.engineLock.withLock({ self.initialSync.generation == request.generation }) else { return }
            self.enqueueInitialChanges(changes, on: engine)
            self.engineLock.withLock { self.initialSync.complete(request.generation) }
        }

        do {
            try finish(prepare())
        } catch {
            Task.detached(priority: .utility) {
                await withBackgroundActivity(reason: "iCloud initial sync") {
                    if let changes = await DatabaseManager.retryRead(prepare) { finish(changes) }
                }
            }
        }
    }

    private func enqueueInitialChanges(
        _ changes: [CKSyncEngine.PendingRecordZoneChange], on engine: CKSyncEngine
    ) {
        engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneName: Self.zoneName))])
        engine.state.add(pendingRecordZoneChanges: changes)
        enqueueDirtyItemStatuses()
        enqueueItemStatusDeletions()
    }

    func clearSyncMetadata() {
        engineLock.withLock {
            initialSync.clear()
            submittedRevisions.removeAll()
            deferredStatusIDs.removeAll()
            deferredDeletionIDs.removeAll()
        }
        downloadLock.withLock {
            database.clearSyncEngineState()
            checkpointBlocked = false
        }
        try? database.removeAllSyncTombstones()
        database.removeAllPendingItemStatuses()
    }

    // MARK: - Change Notifications

    public func noteFeedChanged(syncID: String?) {
        guard let syncID else { return }
        engine?.state.add(pendingRecordZoneChanges: [.saveRecord(Self.recordID(for: syncID))])
    }

    public func noteFeedDeleted(syncID: String?) {
        guard let syncID else { return }
        database.setSyncEngineStateData(nil, forKey: Self.archivedRecordKeyPrefix + syncID)
        engine?.state.add(pendingRecordZoneChanges: [.deleteRecord(Self.recordID(for: syncID))])
    }

    public func noteListChanged(syncID: String?) {
        noteFeedChanged(syncID: syncID)
    }

    public func noteListDeleted(syncID: String?) {
        noteFeedDeleted(syncID: syncID)
    }

    // MARK: - Item Status Sync

    /// Cheap hot-path hook: coalesces status writes into a single debounced
    /// background enqueue so marking items read never blocks the caller and
    /// bulk operations queue at most one upload pass.
    public func noteItemStatusChanged() {
        guard Self.isEnabled else { return }
        engineLock.lock()
        guard underlyingEngine != nil, !itemStatusEnqueueScheduled else {
            engineLock.unlock()
            return
        }
        itemStatusEnqueueScheduled = true
        engineLock.unlock()
        Task.detached { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self else { return }
            await withBackgroundActivity(reason: "iCloud sync status enqueue") {
                self.enqueueDirtyItemStatuses()
            }
        }
    }

    func enqueueDirtyItemStatuses() {
        statusQueueLock.lock()
        defer { statusQueueLock.unlock() }
        engineLock.lock()
        itemStatusEnqueueScheduled = false
        let engine = underlyingEngine
        engineLock.unlock()
        guard let engine else { return }
        let pending = engine.state.pendingRecordZoneChanges.reduce(into: Set<String>()) { result, change in
            if case .saveRecord(let recordID) = change, Self.isItemStatusID(recordID.recordName) {
                result.insert(recordID.recordName)
            }
        }
        let capacity = Self.maxItemStatusEnqueuePerPass - pending.count
        guard capacity > 0 else { return }
        let excluded = engineLock.withLock { deferredStatusIDs.union(pending) }
        var syncIDs: [(url: String, syncID: String)] = []
        do {
            try database.writeBatch {
                let dirty = try database.dirtyItemStatuses(limit: capacity, excluding: Array(excluded))
                syncIDs = dirty.map { (url: $0.url, syncID: Self.itemStatusSyncID(forURL: $0.url)) }
                try database.setItemStatusSyncIDs(syncIDs)
                try database.removeSyncTombstones(syncIDs: syncIDs.map(\.syncID))
            }
        } catch {
            if statusRetryCount < 5 {
                statusRetryCount += 1
                noteItemStatusChanged()
            } else {
                engineLock.withLock { needsReplay = true }
            }
            return
        }
        statusRetryCount = 0
        guard !syncIDs.isEmpty else { return }
        engine.state.remove(pendingRecordZoneChanges: syncIDs.map { .deleteRecord(Self.recordID(for: $0.syncID)) })
        let changes = syncIDs.map { CKSyncEngine.PendingRecordZoneChange.saveRecord(Self.recordID(for: $0.syncID)) }
        engine.state.add(pendingRecordZoneChanges: changes)
        log("CloudSyncEngine", "Enqueued \(changes.count) item statuses")
    }

    /// The deletions are kept as tombstones and handed to the engine a chunk
    /// at a time, for the same reason status uploads are capped.
    public func noteItemStatusesDeleted(syncIDs: [String]) {
        guard engine != nil, !syncIDs.isEmpty else { return }
        Task.detached(priority: .utility) { [weak self] in
            guard let self else { return }
            await withBackgroundActivity(reason: "iCloud sync status deletions") {
                self.database.removeSyncEngineStateData(
                    forKeys: syncIDs.map { Self.archivedRecordKeyPrefix + $0 }
                )
                self.enqueueItemStatusDeletions()
            }
        }
    }

    func enqueueItemStatusDeletions() {
        statusQueueLock.lock()
        defer { statusQueueLock.unlock() }
        guard let engine else { return }
        let isAlreadyDraining = engine.state.pendingRecordZoneChanges.contains { change in
            guard case .deleteRecord(let recordID) = change else { return false }
            return Self.isItemStatusID(recordID.recordName)
        }
        guard !isAlreadyDraining else { return }
        guard let syncIDs = try? database.syncTombstoneIDs(
            withPrefix: Self.itemStatusIDPrefix, limit: Self.maxItemStatusEnqueuePerPass,
            excluding: engineLock.withLock { Array(deferredDeletionIDs) }
        ) else {
            requestReplay(on: engine)
            return
        }
        guard !syncIDs.isEmpty else { return }
        engine.state.add(pendingRecordZoneChanges: syncIDs.map { .deleteRecord(Self.recordID(for: $0)) })
        log("CloudSyncEngine", "Enqueued \(syncIDs.count) item status deletions")
    }

    private func migrateItemStatusesIfNeeded() -> Bool {
        guard !UserDefaults.standard.bool(forKey: Self.didMigrateItemStatusesKey) else { return true }
        do {
            try database.migrateItemStatusesForSync()
        } catch {
            log("CloudSyncEngine", "Cannot prepare item statuses: \(error)")
            return false
        }
        UserDefaults.standard.set(true, forKey: Self.didMigrateItemStatusesKey)
        return true
    }

    static func itemStatusSyncID(forURL url: String) -> String {
        let digest = SHA256.hash(data: Data(url.utf8))
        return itemStatusIDPrefix + digest.map { String(format: "%02x", $0) }.joined()
    }

    static func isItemStatusID(_ recordName: String) -> Bool {
        recordName.hasPrefix(itemStatusIDPrefix)
    }

    static func isListID(_ recordName: String) -> Bool {
        recordName.hasPrefix(DatabaseManager.listSyncIDPrefix)
    }

    // MARK: - Manual Sync

    public func syncNow() async throws {
        guard let engine else { throw CKError(.serviceUnavailable) }
        engineLock.withLock {
            deferredStatusIDs.removeAll()
            deferredDeletionIDs.removeAll()
        }
        if let rebuild = engineLock.withLock({ initialSync.rebuildStatuses }) {
            queueInitialSync(on: engine, rebuildStatuses: rebuild)
            guard engineLock.withLock({ initialSync.rebuildStatuses == nil }) else { throw CKError(.internalError) }
        }
        guard migrateItemStatusesIfNeeded(), replayDownloads() else { throw CKError(.internalError) }
        do {
            try await Self.syncWithConflictRecovery {
                guard self.engine === engine else { throw CancellationError() }
                try self.replayPendingUploads(on: engine)
                self.enqueueDirtyItemStatuses()
                self.enqueueItemStatusDeletions()
                try await engine.sendChanges()
            } fetch: {
                try await engine.fetchChanges()
                guard self.engine === engine else { throw CancellationError() }
                guard self.replayDownloads() else { throw CKError(.internalError) }
            }
        } catch {
            log("CloudSyncEngine", "Sync Now failed: \(error)")
            throw error
        }
    }

    public func accountStatus() async -> CKAccountStatus {
        guard CloudKitEntitlement.isAvailable else { return .couldNotDetermine }
        let container = CKContainer(identifier: Self.containerIdentifier)
        return (try? await container.accountStatus()) ?? .couldNotDetermine
    }

    // MARK: - Helpers

    static func recordID(for syncID: String) -> CKRecord.ID {
        CKRecord.ID(recordName: syncID, zoneID: zoneID)
    }

    func markSynced() {
        guard !downloadLock.withLock({ checkpointBlocked }), (try? database.oldestDownload() == nil) == true else { return }
        UserDefaults.standard.set(Date(), forKey: Self.lastSyncedAtDefaultsKey)
    }

    func loadEngineState() throws -> CKSyncEngine.State.Serialization? {
        guard let data = try database.readSyncEngineStateData(forKey: Self.engineStateKey) else { return nil }
        do {
            return try JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: data)
        } catch {
            log("CloudSyncEngine", "Rebuilding incompatible sync state: \(error)")
            return nil
        }
    }

    func persistEngineState(_ stateSerialization: CKSyncEngine.State.Serialization) {
        guard !downloadLock.withLock({ checkpointBlocked }) else { return }
        guard let data = try? JSONEncoder().encode(stateSerialization) else { return }
        database.setSyncEngineStateData(data, forKey: Self.engineStateKey)
    }
}
