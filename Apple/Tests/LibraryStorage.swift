import SQLite3
import CloudKit
import Foundation
@testable import Hanami

func check(_ condition: Bool, line: Int = #line) {
    precondition(condition, "Library storage check failed on line \(line)")
}

func temporaryLocation() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
}

func executeFixture(_ sql: String, at location: URL) {
    var connection: OpaquePointer?
    check(sqlite3_open(location.path, &connection) == SQLITE_OK)
    defer { sqlite3_close(connection) }
    check(sqlite3_exec(connection, sql, nil, nil, nil) == SQLITE_OK)
}

func feedRecord(_ syncID: String, url: String, title: String, modifiedAt: Date) -> CKRecord {
    let record = CKRecord(recordType: "Feed", recordID: CloudSyncEngine.recordID(for: syncID))
    record["url"] = url
    record["title"] = title
    record["userModifiedAt"] = modifiedAt
    return record
}

let location = temporaryLocation()
defer { try? FileManager.default.removeItem(at: location) }
let database = try DatabaseManager(testDatabaseURL: location)
let later = Date().addingTimeInterval(60)

let movedID = try database.insertFeed(title: "Moved", url: "https://example.org/old", siteURL: "")
let movedSyncID = try database.feed(byID: movedID)!.syncID!
let holderID = try database.insertFeed(title: "Holder", url: "https://example.org/new", siteURL: "")
let engine = CloudSyncEngine(database: database)
let clashing = feedRecord(movedSyncID, url: "https://example.org/new", title: "Renamed", modifiedAt: later)
let following = feedRecord("following", url: "https://example.org/following", title: "Following", modifiedAt: later)
check(engine.receiveChanges(records: [clashing, following], deletions: []))
try check(database.oldestDownload() == nil)
try check(database.feed(byID: movedID)?.url == "https://example.org/old")
try check(database.feed(byID: movedID)?.title == "Renamed")
try check(database.feed(byID: holderID)?.url == "https://example.org/new")
try check(database.feed(bySyncID: "following")?.title == "Following")

let relocated = feedRecord(movedSyncID, url: "https://example.org/free", title: "Renamed", modifiedAt: later.addingTimeInterval(60))
check(engine.receiveChanges(records: [relocated], deletions: []))
try check(database.feed(byID: movedID)?.url == "https://example.org/free")

try database.setSyncEngineStateData([(key: "kept", data: Data([1]))])
check(database.syncEngineStateData(forKey: "kept") == Data([1]))
executeFixture("ALTER TABLE sync_state RENAME TO unavailable_state", at: location)
do {
    try database.setSyncEngineStateData([(key: "lost", data: Data([2]))])
    preconditionFailure("A failed sync state write was reported as saved")
} catch {}
let unsaved = feedRecord("unsaved", url: "https://example.org/unsaved", title: "Unsaved", modifiedAt: later)
check(!engine.receiveChanges(records: [unsaved], deletions: []))
try check(database.feed(bySyncID: "unsaved") == nil)
executeFixture("ALTER TABLE unavailable_state RENAME TO sync_state", at: location)
let relaunched = CloudSyncEngine(database: database)
check(relaunched.receiveChanges(records: [unsaved], deletions: []))
try check(database.feed(bySyncID: "unsaved")?.title == "Unsaved")

func insertBookmark(_ url: String, inFolder folderID: Int64) throws -> Int64 {
    let articleID = try database.insertArticles(
        feedID: holderID, articles: [.init(title: "Saved", url: url, data: .init())]
    )[0]
    try database.setBookmarked(id: articleID, bookmarked: true)
    try database.setBookmarkFolder(articleID: articleID, folderID: folderID)
    return articleID
}

let keptFolderID = try database.insertBookmarkFolder(name: "Kept", icon: "folder", sortOrder: 0)
let keptArticleID = try insertBookmark("https://example.org/kept", inFolder: keptFolderID)
try database.deleteBookmarkFolder(id: keptFolderID, removeBookmarks: false)
try check(database.bookmarkFolder(byID: keptFolderID) == nil)
try check(database.bookmarkFolderID(forArticleID: keptArticleID) == nil)
try check(database.article(byID: keptArticleID)?.isBookmarked == true)

let clearedFolderID = try database.insertBookmarkFolder(name: "Cleared", icon: "folder", sortOrder: 1)
let clearedArticleID = try insertBookmark("https://example.org/cleared", inFolder: clearedFolderID)
try database.deleteBookmarkFolder(id: clearedFolderID, removeBookmarks: true)
try check(database.bookmarkFolder(byID: clearedFolderID) == nil)
try check(database.article(byID: clearedArticleID)?.isBookmarked == false)

let brokenFolderID = try database.insertBookmarkFolder(name: "Broken", icon: "folder", sortOrder: 2)
let brokenArticleID = try insertBookmark("https://example.org/broken", inFolder: brokenFolderID)
executeFixture("ALTER TABLE bookmark_folders RENAME TO unavailable_folders", at: location)
do {
    try database.deleteBookmarkFolder(id: brokenFolderID, removeBookmarks: true)
    preconditionFailure("A failed folder delete was reported as done")
} catch {}
executeFixture("ALTER TABLE unavailable_folders RENAME TO bookmark_folders", at: location)
try check(database.article(byID: brokenArticleID)?.isBookmarked == true)
try check(database.bookmarkFolderID(forArticleID: brokenArticleID) == brokenFolderID)

executeFixture("ALTER TABLE articles RENAME TO unavailable_articles", at: location)
do {
    _ = try database.insertArticles(
        feedID: holderID, articles: [.init(title: "Lost", url: "https://example.org/lost", data: .init())]
    )
    preconditionFailure("A failed content save was reported as saved")
} catch {}
executeFixture("ALTER TABLE unavailable_articles RENAME TO articles", at: location)
print("Library storage checks passed")
