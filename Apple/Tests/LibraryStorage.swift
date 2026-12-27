// Keep to calls that never reach `CloudSyncEngine.shared`: it opens the library of the Reader installed on this Mac.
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
executeFixture("""
    CREATE TRIGGER refuse_record_state BEFORE INSERT ON sync_state WHEN NEW.key LIKE 'record.%'
    BEGIN SELECT RAISE(ABORT, 'record state unavailable'); END
    """, at: location)
do {
    try database.setSyncEngineStateData([(key: "record.lost", data: Data([2]))])
    preconditionFailure("A failed sync state write was reported as saved")
} catch {}
let unsaved = feedRecord("unsaved", url: "https://example.org/unsaved", title: "Unsaved", modifiedAt: later)
check(!engine.receiveChanges(records: [unsaved], deletions: []))
try check(database.feed(bySyncID: "unsaved") == nil)
try check(database.oldestDownload() != nil)
check(!engine.replayDownloads())
try check(database.feed(bySyncID: "unsaved") == nil)
executeFixture("DROP TRIGGER refuse_record_state", at: location)
check(engine.replayDownloads())
try check(database.oldestDownload() == nil)
try check(database.feed(bySyncID: "unsaved")?.title == "Unsaved")

func insertBookmark(_ url: String, inFolder folderID: Int64) throws -> Int64 {
    let articleID = try database.insertArticles(
        feedID: holderID, articles: [.init(title: "Saved", url: url, data: .init())]
    )[0]
    executeFixture("UPDATE articles SET is_bookmarked = 1 WHERE id = \(articleID)", at: location)
    try database.setBookmarkFolder(articleID: articleID, folderID: folderID)
    return articleID
}

let keptFolderID = try database.insertBookmarkFolder(name: "Kept", icon: "folder", sortOrder: 0)
let keptArticleID = try insertBookmark("https://example.org/kept", inFolder: keptFolderID)
try database.deleteBookmarkFolder(id: keptFolderID, removeBookmarks: false)
try check(database.bookmarkFolder(byID: keptFolderID) == nil)
try check(database.bookmarkFolderID(forArticleID: keptArticleID) == nil)
try check(database.article(byID: keptArticleID)?.isBookmarked == true)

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

try database.updateLastAccessed(articleID: keptArticleID)
executeFixture(
    "CREATE TRIGGER refuse_clear BEFORE DELETE ON reading_events BEGIN SELECT RAISE(ABORT, 'test'); END",
    at: location
)
do {
    try database.clearAccessHistory()
    preconditionFailure()
} catch {
    try check(database.recentlyAccessedArticles().first?.id == keptArticleID)
}
executeFixture("DROP TRIGGER refuse_clear", at: location)
try database.clearAccessHistory()
try check(database.recentlyAccessedArticles().isEmpty)
executeFixture("""
    CREATE TEMP TABLE history_check (total INTEGER CHECK(total = 0));
    INSERT INTO history_check SELECT COUNT(*) FROM reading_events;
    INSERT INTO history_check SELECT COUNT(*) FROM articles
        WHERE first_opened_at IS NOT NULL OR last_accessed IS NOT NULL OR open_count <> 0;
    """, at: location)
try check(database.article(byID: keptArticleID)?.isBookmarked == true)

let edited = try database.feed(byID: holderID)!
for input in ["", "  ", "https://", "invalid", "file:///tmp/sample"] {
    check(edited.editedURL(input) == edited.url)
}
check(edited.editedURL(" https://example.org/changed ") == "https://example.org/changed")
for input in ["https://example.org/記事.xml", "https://例え.テスト/rss"] {
    check(edited.editedURL(input) == input)
}

try database.setCustomTitle("Travel paperwork", forArticleID: keptArticleID)
try check(database.searchArticles(query: "paperwork").contains { $0.id == keptArticleID })
let undatedID = try database.insertArticles(
    feedID: holderID, articles: [.init(title: "Undated", url: "https://example.org/undated", data: .init())]
)[0]
try database.addBookmarkTag(named: "Trip", toArticleID: keptArticleID)
try database.addBookmarkTag(named: "Trip", toArticleID: undatedID)
let tripID = try database.bookmarkTagID(named: "Trip")!
try check(database.bookmarkTagCounts()[tripID] == 1)
try database.deleteArticles(olderThan: Date())
try check(database.article(byID: undatedID) != nil)
let suite = "ReaderTests." + UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
defer { defaults.removePersistentDomain(forName: suite) }
check(iCloudBackupManager.BackupInterval.configured(in: defaults) == .everyNight)
defaults.set(0, forKey: "iCloudBackup.Interval")
check(iCloudBackupManager.BackupInterval.configured(in: defaults) == .off)

print("Library storage checks passed")
