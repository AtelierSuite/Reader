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
let cleanup = DispatchSemaphore(value: 0)
Task.detached {
    withUnsafeCurrentTask { $0?.cancel() }
    do {
        _ = try reopened.deleteItemsAndQueueStatusDeletions(olderThan: nil, includeBookmarks: true, keeping: [])
        preconditionFailure("Cancelled cleanup committed")
    } catch is CancellationError {
        cleanup.signal()
    } catch {
        preconditionFailure("Unexpected cleanup error: \(error)")
    }
}
check(cleanup.wait(timeout: .now() + 5) == .success)
try check(database.itemStatus(byStatusSyncID: statusID)?.isBookmarked == true)
check(database.syncTombstoneIDs(withPrefix: "status.", limit: 5).isEmpty)
try check(reopened.deleteItemsAndQueueStatusDeletions(olderThan: nil, includeBookmarks: true, keeping: []) == [statusID])
check(database.syncTombstoneIDs(withPrefix: "status.", limit: 5) == [statusID])
check(database.syncTombstoneIDs(withPrefix: "status.", limit: 5, excluding: [statusID]).isEmpty)
try reopened.deleteFeed(id: feedID, recordDeletion: true)
try check(database.allSyncTombstoneIDs() == [feedSyncID])

let engine = CloudSyncEngine(database: reopened)
let remote = CKRecord(recordType: "Feed", recordID: CloudSyncEngine.recordID(for: "remote"))
remote["url"] = "https://example.org/remote"
remote["title"] = "Remote"
remote["userModifiedAt"] = Date()
let completed = DispatchSemaphore(value: 0)
Task.detached {
    withUnsafeCurrentTask { $0?.cancel() }
    check(!engine.receiveChanges(records: [remote], deletions: []))
    completed.signal()
}
check(completed.wait(timeout: .now() + 5) == .success)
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

let recoveryCompleted = DispatchSemaphore(value: 0)
Task.detached {
    do {
        try await checkConflictRecovery()
    } catch {
        preconditionFailure("Conflict recovery failed: \(error)")
    }
    recoveryCompleted.signal()
}
check(recoveryCompleted.wait(timeout: .now() + 5) == .success)
print("Sync recovery checks passed")
