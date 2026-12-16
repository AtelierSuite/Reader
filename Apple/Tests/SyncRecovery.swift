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
print("Sync recovery checks passed")
