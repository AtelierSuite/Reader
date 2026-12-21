import SQLite3
import CloudKit
import Foundation
@testable import Hanami

func check(_ condition: Bool, line: Int = #line) {
    precondition(condition, "Sync recovery failed on line \(line)")
}

let location = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer { try? FileManager.default.removeItem(at: location) }

let database = try DatabaseManager(testDatabaseURL: location)
let feedID = try database.insertFeed(title: "Original", url: "https://example.org/feed", siteURL: "")
let feedSyncID = try database.feed(byID: feedID)!.syncID!
let listID = try database.insertList(name: "Test", icon: "star", sortOrder: 0)
let listSyncID = database.listSyncID(forListID: listID)!
let original = database.feedUserModifiedAt(syncID: feedSyncID)!
let edited = original.addingTimeInterval(1)
try database.saveUserPagePreference(pageKey: "today", hidesReadContent: true)
let pageID = try database.pagePreferenceSyncIDsNeedingSync()[0]
let pageDate = try database.pagePreference(bySyncID: pageID)!.userModifiedAt

let reopened = try DatabaseManager(testDatabaseURL: location)
try check(Set(reopened.pendingUploadIDs()) == [feedSyncID, listSyncID])
try reopened.setFeedUserModifiedAt(feedID: feedID, date: edited)
try check(reopened.acknowledgeUpload(syncID: feedSyncID, modifiedAt: original))
try check(!reopened.acknowledgeUpload(syncID: feedSyncID, modifiedAt: edited))
try check(reopened.pendingUploadIDs() == [listSyncID])
try check(reopened.acknowledgeUpload(syncID: pageID, modifiedAt: .distantPast))
try check(!reopened.acknowledgeUpload(syncID: pageID, modifiedAt: pageDate))
try check(reopened.pagePreferenceSyncIDsNeedingSync().isEmpty)

let itemURL = "https://example.org/item"
let statusID = "status.test"
try reopened.applyRemoteItemStatus(url: itemURL, isRead: true, isBookmarked: true,
                                   modifiedAt: 123, syncID: statusID)
try reopened.insertArticles(feedID: feedID, articles: [.init(title: "Test", url: itemURL, data: .init())])
try check(reopened.dirtyItemStatuses().isEmpty)
try reopened.migrateItemStatusesForSync()
try check(reopened.dirtyItemStatuses().first?.modifiedAt == 123)
try check(reopened.dirtyItemStatuses(excluding: [statusID]).isEmpty)
try check(reopened.acknowledgeUpload(syncID: statusID, modifiedAt: .distantPast))
try check(!reopened.acknowledgeUpload(syncID: statusID, modifiedAt: Date(timeIntervalSince1970: 123)))
try check(reopened.dirtyItemStatuses().isEmpty)

do {
    try reopened.writeBatch {
        try reopened.deleteFeed(id: feedID, recordDeletion: true)
        throw CancellationError()
    }
} catch is CancellationError {}
try check(reopened.feed(byID: feedID) != nil)
try check(reopened.allSyncTombstoneIDs().isEmpty)
await Task.detached {
    withUnsafeCurrentTask { $0?.cancel() }
    do {
        _ = try reopened.deleteItemsAndQueueStatusDeletions(olderThan: nil, includeBookmarks: true, keeping: [])
        preconditionFailure("Cancelled cleanup committed")
    } catch is CancellationError {
        return
    } catch {
        preconditionFailure("Unexpected cleanup error: \(error)")
    }
}.value
try check(database.itemStatus(byStatusSyncID: statusID)?.isBookmarked == true)
try check(database.syncTombstoneIDs(withPrefix: "status.", limit: 5).isEmpty)
try check(reopened.deleteItemsAndQueueStatusDeletions(olderThan: nil, includeBookmarks: true, keeping: []) == [statusID])
try check(database.syncTombstoneIDs(withPrefix: "status.", limit: 5) == [statusID])
try check(database.syncTombstoneIDs(withPrefix: "status.", limit: 5, excluding: [statusID]).isEmpty)
try reopened.deleteFeed(id: feedID, recordDeletion: true)
try check(database.allSyncTombstoneIDs() == [feedSyncID])

let engine = CloudSyncEngine(database: reopened)
let remote = CKRecord(recordType: "Feed", recordID: CloudSyncEngine.recordID(for: "remote"))
remote["url"] = "https://example.org/remote"
remote["title"] = "Remote"
remote["userModifiedAt"] = Date()
await Task.detached {
    withUnsafeCurrentTask { $0?.cancel() }
    check(!engine.receiveChanges(records: [remote], deletions: []))
}.value
try check(database.oldestDownload() != nil)
try check(database.feed(bySyncID: "remote") == nil)
let relaunched = CloudSyncEngine(database: database)
check(relaunched.replayDownloads())
try check(database.oldestDownload() == nil)
try check(database.feed(bySyncID: "remote")?.title == "Remote")
try check(!database.pendingUploadIDs().contains("remote"))
check(relaunched.receiveChanges(records: [], deletions: ["remote"]))
try check(database.feed(bySyncID: "remote") == nil)
try check(!database.allSyncTombstoneIDs().contains("remote"))

let first = CKRecord(recordType: "Feed", recordID: CloudSyncEngine.recordID(for: "first"))
first["url"] = "https://example.org/shared"
first["title"] = "Earlier"
first["userModifiedAt"] = original
let second = CKRecord(recordType: "Feed", recordID: CloudSyncEngine.recordID(for: "second"))
second["url"] = first["url"]
second["title"] = "Later"
second["userModifiedAt"] = edited
let list = CKRecord(recordType: "List", recordID: CloudSyncEngine.recordID(for: "list.shared"))
list["name"] = "Shared"
list["memberFeedSyncIDs"] = ["second"]
for order in [[first, second], [second, first]] {
    let testURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: testURL) }
    let device = try DatabaseManager(testDatabaseURL: testURL)
    let receiver = CloudSyncEngine(database: device)
    check(receiver.receiveChanges(records: [list] + order, deletions: []))
    try check(device.allFeeds().count == 1)
    let shared = try device.feed(bySyncID: "first")!
    check(shared.title == "Later")
    try check(device.pendingUploadIDs() == ["first"])
    try check(device.syncedList(bySyncID: "list.shared")?.memberFeedSyncIDs == ["first"])
    try check(Set(device.deleteFeed(id: shared.id, recordDeletion: true)) == ["first", "second"])
    try check(Set(device.allSyncTombstoneIDs()) == ["first", "second"])
}

func executeFixture(_ sql: String) {
    var connection: OpaquePointer?
    check(sqlite3_open(location.path, &connection) == SQLITE_OK)
    defer { sqlite3_close(connection) }
    check(sqlite3_exec(connection, sql, nil, nil, nil) == SQLITE_OK)
}

executeFixture("""
    ALTER TABLE feeds DROP COLUMN needs_sync;
    ALTER TABLE lists DROP COLUMN needs_sync;
    ALTER TABLE page_preferences DROP COLUMN quick_access_order;
    UPDATE lists SET sync_id = NULL, user_modified_at = NULL;
    """)
let upgraded = try DatabaseManager(testDatabaseURL: location)
let legacyID = try upgraded.backfillListSyncIDs()[0]
try check(upgraded.pendingUploadIDs() == [legacyID])
check(upgraded.listAwaitsFirstSync(listID: listID))
try check(!upgraded.acknowledgeUpload(syncID: legacyID, modifiedAt: nil))
check(!upgraded.listAwaitsFirstSync(listID: listID))
try check(upgraded.pendingUploadIDs().isEmpty)

let localID = try upgraded.insertFeed(title: "Local", url: "https://example.org/local", siteURL: "")
let localSyncID = try upgraded.feed(byID: localID)!.syncID!
let uploader = CloudSyncEngine(database: upgraded)
executeFixture("ALTER TABLE feed_rules RENAME TO unavailable_rules")
check(uploader.uploadSnapshot(for: localSyncID) == nil)
try check(upgraded.pendingUploadIDs() == [localSyncID])
executeFixture("ALTER TABLE unavailable_rules RENAME TO feed_rules")
check(uploader.uploadSnapshot(for: localSyncID)?["title"] as? String == "Local")
func checkConflictRecovery() async throws {
    let conflict = CKError(.serverRecordChanged)
    func partial(_ errors: [CKError]) -> CKError {
        let failures = Dictionary(uniqueKeysWithValues: errors.enumerated().map { index, error in
            (CloudSyncEngine.recordID(for: index == 0 ? "status.test" : "feed-\(index)"), error)
        })
        return CKError(.partialFailure, userInfo: [CKPartialErrorsByItemIDKey: failures])
    }

    let batch = partial([conflict, conflict, conflict])
    var events: [String] = []
    try await CloudSyncEngine.syncWithConflictRecovery {
        events.append("send")
        if events.count == 1 { throw batch }
    } fetch: {
        events.append("fetch")
    }
    check(events == ["send", "fetch", "send", "fetch"])

    for failure in [partial([]), partial([conflict, CKError(.quotaExceeded)]), conflict] {
        events = []
        do {
            try await CloudSyncEngine.syncWithConflictRecovery {
                events.append("send")
                throw failure
            } fetch: {
                events.append("fetch")
            }
            preconditionFailure("Unresolved sync failure was suppressed")
        } catch let error as CKError {
            check(error.code == failure.code)
        }
        check(events == (failure.code == .serverRecordChanged ? ["send", "fetch", "send"] : ["send"]))
    }
}

try await checkConflictRecovery()

@MainActor
func checkQuickAccessRecovery() throws {
    let suite = UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let preferences = TodayQuickAccessPreferences(database: upgraded, defaults: defaults)
    let items: [TodayQuickAccessItem] = [.feedSection(.note), .bookmarks, .allContent]
    preferences.setHidden(true, for: .bookmarks)
    var writer: OpaquePointer?
    check(sqlite3_open(location.path, &writer) == SQLITE_OK)
    defer { sqlite3_close(writer) }
    check(sqlite3_exec(writer, "BEGIN IMMEDIATE", nil, nil, nil) == SQLITE_OK)
    preferences.setHidden(true, for: .feedSection(.note))
    preferences.saveOrder(items.reversed())
    try check(upgraded.todayQuickAccessSettings().hiddenIDs == ["bookmarks"])
    check(sqlite3_exec(writer, "ROLLBACK", nil, nil, nil) == SQLITE_OK)
    let relaunched = TodayQuickAccessPreferences(database: upgraded, defaults: defaults)
    check(relaunched.visible(items) == [.allContent])
    try check(upgraded.todayQuickAccessSettings().hiddenIDs == ["bookmarks", "section.note"])
    relaunched.setHidden(false, for: .bookmarks)
    let restored = TodayQuickAccessPreferences(database: upgraded, defaults: defaults)
    check(restored.visible(items) == [.allContent, .bookmarks])
    check(sqlite3_exec(writer, "BEGIN EXCLUSIVE", nil, nil, nil) == SQLITE_OK)
    let interrupted = TodayQuickAccessPreferences(database: upgraded, defaults: defaults)
    defaults.removePersistentDomain(forName: suite)
    let uncached = TodayQuickAccessPreferences(database: upgraded, defaults: defaults)
    check(interrupted.visible(items) == [.allContent, .bookmarks])
    check(sqlite3_exec(writer, "ROLLBACK", nil, nil, nil) == SQLITE_OK)
    uncached.retryIfNeeded()
    check(uncached.visible(items) == [.allContent, .bookmarks])
    restored.reset()
    interrupted.retryIfNeeded()
    check(interrupted.visible(items) == items)
    try check(upgraded.todayQuickAccessSettings() == .empty)

    let legacy = try DatabaseManager(testDatabaseURL: location.appendingPathExtension("legacy"))
    defer { try? FileManager.default.removeItem(at: location.appendingPathExtension("legacy")) }
    try legacy.saveTodayQuickAccessSettings(.init(order: ["bookmarks", "following"], hiddenIDs: ["section.note"]))
    let stale = TodayQuickAccessPreferences(database: legacy, defaults: defaults)
    try legacy.saveTodayQuickAccessSettings(.init(order: ["following", "bookmarks"], hiddenIDs: ["section.dmm"]))
    stale.setHidden(true, for: .analytics)
    try check(legacy.todayQuickAccessSettings() == .init(
        order: ["following", "bookmarks"], hiddenIDs: ["section.dmm", "analytics"]
    ))
}

try checkQuickAccessRecovery()

@MainActor
func checkQuickAccessSync() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let phone = try DatabaseManager(testDatabaseURL: folder.appendingPathComponent("phone"))
    let desktop = try DatabaseManager(testDatabaseURL: folder.appendingPathComponent("desktop"))
    let phoneEngine = CloudSyncEngine(database: phone)
    let desktopEngine = CloudSyncEngine(database: desktop)
    let phoneHidden: Set<String> = ["section.dlsite", "section.dmm", "section.note"]
    let desktopHidden: Set<String> = ["section.note", "section.bluesky"]
    try phone.saveTodayQuickAccessSettings(.init(order: [], hiddenIDs: phoneHidden))
    try desktop.saveTodayQuickAccessSettings(.init(order: ["analytics"], hiddenIDs: desktopHidden))
    try phone.backfillQuickAccessSettings()
    try desktop.backfillQuickAccessSettings()
    let phoneRecords = try phone.pagePreferenceSyncIDsNeedingSync().compactMap(phoneEngine.uploadSnapshot)
    let desktopRecords = try desktop.pagePreferenceSyncIDsNeedingSync().compactMap(desktopEngine.uploadSnapshot)
    check(desktopEngine.receiveChanges(records: phoneRecords, deletions: []))
    check(phoneEngine.receiveChanges(records: desktopRecords, deletions: []))
    let combined = phoneHidden.union(desktopHidden)
    try check(desktop.todayQuickAccessSettings() == .init(order: ["analytics"], hiddenIDs: combined))
    try check(phone.todayQuickAccessSettings().hiddenIDs == combined)
    try check(phone.todayQuickAccessSettings().order == ["analytics"])
    try check(desktop.pagePreferenceSyncIDsNeedingSync().count == 2)
    let visibleAgain = combined.subtracting(["section.dmm"])
    try phone.saveTodayQuickAccessSettings(.init(order: [], hiddenIDs: visibleAgain), changedVisibility: ["section.dmm"])
    let updated = try phone.pagePreferenceSyncIDsNeedingSync().compactMap(phoneEngine.uploadSnapshot)
    check(desktopEngine.receiveChanges(records: updated + phoneRecords, deletions: []))
    try desktop.backfillQuickAccessSettings()
    try check(desktop.todayQuickAccessSettings().hiddenIDs == visibleAgain)

    let phoneID = try phone.insertList(name: "Synced", icon: "star", sortOrder: 0)
    let unrelatedID = try desktop.insertList(name: "Other", icon: "star", sortOrder: 0)
    let syncID = phone.listSyncID(forListID: phoneID)!
    let itemID = TodayQuickAccessItem.list(phoneID).id
    let orderedIDs = ["analytics", "following", itemID, "bookmarks"]
    try phone.saveTodayQuickAccessSettings(
        .init(order: orderedIDs, hiddenIDs: [itemID]), changedVisibility: [itemID], orderChanged: true
    )
    let preferences = try phone.pagePreferenceSyncIDsNeedingSync().compactMap(phoneEngine.uploadSnapshot)
    check(desktopEngine.receiveChanges(records: preferences, deletions: []))
    let suite = UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let editor = TodayQuickAccessPreferences(database: desktop, defaults: defaults)
    editor.saveOrder([.bookmarks, .analytics, .allContent])
    let orderID = DatabaseManager.pagePreferenceSyncID(forPageKey: DatabaseManager.quickAccessOrderKey)
    let reordered = desktopEngine.uploadSnapshot(for: orderID)!
    check(reordered["quickAccessOrder"] as? [String] == ["bookmarks", "following", syncID, "analytics", "allContent"])
    check(phoneEngine.receiveChanges(records: [reordered] + desktopRecords, deletions: []))
    try check(phone.todayQuickAccessSettings().order == ["bookmarks", "following", itemID, "analytics", "allContent"])
    check(desktopEngine.receiveChanges(records: [phoneEngine.uploadSnapshot(for: syncID)!], deletions: []))
    let desktopID = desktop.localListID(bySyncID: syncID)!
    check(desktopID != unrelatedID)
    editor.refreshSettings()
    check(editor.ordered([.analytics, .list(desktopID), .bookmarks]) == [.bookmarks, .list(desktopID), .analytics])
    let hidden = try desktop.todayQuickAccessSettings().hiddenIDs
    check(hidden.contains(TodayQuickAccessItem.list(desktopID).id))
    check(!hidden.contains(TodayQuickAccessItem.list(unrelatedID).id))
    editor.reset()
    check(phoneEngine.receiveChanges(records: [desktopEngine.uploadSnapshot(for: orderID)!], deletions: []))
    try check(phone.todayQuickAccessSettings().order.isEmpty)
    try check(phone.todayQuickAccessSettings().hiddenIDs.contains(itemID))
}

try checkQuickAccessSync()
func checkInterruptedSyncReads() throws {
    check(upgraded.fixup())
    check(upgraded.fixup())
    try upgraded.setSyncEngineStateData([(key: CloudSyncEngine.engineStateKey, data: Data("invalid".utf8))])
    try check(uploader.loadEngineState() == nil)
    check(uploader.rememberFailedSaves(["keep"]))
    let saved = try upgraded.readSyncEngineStateData(forKey: CloudSyncEngine.failedSavesKey)
    check(saved != nil)
    executeFixture("ALTER TABLE sync_state RENAME TO unavailable_state")
    do {
        _ = try uploader.loadEngineState()
        check(false)
    } catch {}
    check(!uploader.rememberFailedSaves(["blocked"]))
    uploader.forgetFailedSaves(["keep"])
    executeFixture("ALTER TABLE unavailable_state RENAME TO sync_state")
    try check(upgraded.readSyncEngineStateData(forKey: CloudSyncEngine.failedSavesKey) == saved)
    executeFixture("""
        CREATE TRIGGER block_state BEFORE INSERT ON sync_state
        BEGIN SELECT RAISE(ABORT, 'unavailable'); END;
        """)
    check(!uploader.rememberFailedSaves(["blocked"]))
    executeFixture("DROP TRIGGER block_state")
    try check(upgraded.readSyncEngineStateData(forKey: CloudSyncEngine.failedSavesKey) == saved)
    executeFixture("ALTER TABLE sync_tombstones RENAME TO unavailable_tombstones")
    do {
        _ = try upgraded.syncTombstoneIDs(withPrefix: "status.", limit: 5)
        check(false)
    } catch {}
    executeFixture("ALTER TABLE unavailable_tombstones RENAME TO sync_tombstones")
    executeFixture("ALTER TABLE lists RENAME TO unavailable_lists")
    do {
        _ = try upgraded.readLocalListID(bySyncID: legacyID)
        check(false)
    } catch {}
    executeFixture("ALTER TABLE unavailable_lists RENAME TO lists")
    try check(upgraded.readLocalListID(bySyncID: legacyID) == listID)
}

try checkInterruptedSyncReads()

func checkFailedSaveRecovery() throws {
    let key = CloudSyncEngine.failedSavesKey
    let invalid = Data("invalid".utf8)
    try upgraded.setSyncEngineStateData([(key: key, data: invalid)])
    check(uploader.rememberFailedSaves(["recovered"]))
    try check(upgraded.readSyncEngineStateData(forKey: key + ".corrupt") == invalid)
    let recovered = try upgraded.readSyncEngineStateData(forKey: key)!
    try check(JSONDecoder().decode([String].self, from: recovered) == ["recovered"])
    let full = try JSONEncoder().encode((0..<CloudSyncEngine.maxRememberedFailedSaves).map(String.init))
    try upgraded.setSyncEngineStateData([(key: key, data: full)])
    try check(!upgraded.pendingUploadIDs().contains(legacyID))
    check(uploader.rememberFailedSaves([legacyID]))
    try check(upgraded.pendingUploadIDs().contains(legacyID))
    try check(upgraded.readSyncEngineStateData(forKey: key) == full)
}

try checkFailedSaveRecovery()

func checkInitialSyncRecovery() {
    let suite = UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    var request = InitialSyncRequest(defaults: defaults)
    let first = request.begin(rebuildStatuses: false)
    check(InitialSyncRequest(defaults: defaults).rebuildStatuses == false)
    let second = request.begin(rebuildStatuses: true)
    request.complete(first.generation)
    request.invalidate()
    request.complete(second.generation)
    var resumed = InitialSyncRequest(defaults: defaults)
    check(resumed.rebuildStatuses == true)
    let retry = resumed.begin(rebuildStatuses: false)
    check(retry.rebuild)
    resumed.complete(retry.generation)
    check(InitialSyncRequest(defaults: defaults).rebuildStatuses == nil)
}

checkInitialSyncRecovery()

func checkStatusRollback() throws {
    let url = "https://example.org/status-rollback"
    let identifier = CloudSyncEngine.itemStatusSyncID(forURL: url)
    _ = try upgraded.insertArticles(feedID: localID, articles: [.init(title: "Rollback", url: url, data: .init())])
    try upgraded.insertSyncTombstone(syncID: identifier)
    executeFixture("""
        CREATE TRIGGER block_deletion BEFORE DELETE ON sync_tombstones
        BEGIN SELECT RAISE(ABORT, 'unavailable'); END;
        """)
    do {
        try upgraded.writeBatch {
            try upgraded.setItemStatusSyncIDs([(url, identifier)])
            try upgraded.removeSyncTombstones(syncIDs: [identifier])
        }
        check(false)
    } catch {}
    executeFixture("DROP TRIGGER block_deletion")
    try check(upgraded.itemStatus(byStatusSyncID: identifier) == nil)
    try check(upgraded.readHasSyncTombstone(syncID: identifier))
}

try checkStatusRollback()

let absent: String?? = await DatabaseManager.retryRead { nil as String? }
check(absent != nil && absent! == nil)
let cancelled = await Task {
    await DatabaseManager.retryRead {
        withUnsafeCurrentTask { $0?.cancel() }
        return 1
    }
}.value
check(cancelled == nil)

@MainActor
func checkAutomaticRecovery() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("locked")
    let store = try DatabaseManager(testDatabaseURL: url)
    let suite = UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let original = TodayQuickAccessSettings(order: ["bookmarks", "following"], hiddenIDs: ["section.note"])
    try store.saveTodayQuickAccessSettings(original)
    var writer: OpaquePointer?
    check(sqlite3_open(url.path, &writer) == SQLITE_OK)
    defer { sqlite3_close(writer) }
    check(sqlite3_exec(writer, "BEGIN EXCLUSIVE", nil, nil, nil) == SQLITE_OK)
    let editor = TodayQuickAccessPreferences(database: store, defaults: defaults)
    editor.setHidden(true, for: .analytics)
    try await Task.sleep(for: .milliseconds(1250))
    check(sqlite3_exec(writer, "ROLLBACK", nil, nil, nil) == SQLITE_OK)
    for _ in 0..<50 {
        if editor.isHidden(.feedSection(.note)) { break }
        try await Task.sleep(for: .milliseconds(100))
    }
    check(editor.isHidden(.feedSection(.note)))
    try check(store.todayQuickAccessSettings() == .init(
        order: original.order, hiddenIDs: original.hiddenIDs.union(["analytics"])
    ))
}

try await checkAutomaticRecovery()
print("Sync recovery checks passed")
