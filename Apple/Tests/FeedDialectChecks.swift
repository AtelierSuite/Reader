import Foundation
@testable import Hanami

func check(_ condition: Bool, line: Int = #line) {
    precondition(condition, "Feed dialect check failed on line \(line)")
}

// Hatena Bookmark private response detection (#442)
check(HatenaBookmarkDialect.isUserBookmarkFeedURL(URL(string: "https://b.hatena.ne.jp/alice/bookmark.rss")!))
check(!HatenaBookmarkDialect.isUserBookmarkFeedURL(URL(string: "https://b.hatena.ne.jp/hotentry/bookmark.rss")!))
check(!HatenaBookmarkDialect.isUserBookmarkFeedURL(URL(string: "https://b.hatena.ne.jp/hotentry.rss")!))
check(!HatenaBookmarkDialect.isUserBookmarkFeedURL(URL(string: "https://example.com/alice/bookmark.rss")!))

let privateHTML = Data("<!DOCTYPE html><html><head><title>Private</title></head></html>".utf8)
let rssXML = Data("<?xml version=\"1.0\"?><rdf:RDF xmlns:rdf=\"http://www.w3.org/1999/02/22-rdf-syntax-ns#\"></rdf:RDF>".utf8)
check(HatenaBookmarkDialect.isPrivateResponse(statusCode: 200, contentType: "text/html; charset=utf-8", data: privateHTML))
check(HatenaBookmarkDialect.isPrivateResponse(statusCode: 200, contentType: "", data: privateHTML))
check(!HatenaBookmarkDialect.isPrivateResponse(statusCode: 200, contentType: "application/xml", data: rssXML))
check(!HatenaBookmarkDialect.isPrivateResponse(statusCode: 404, contentType: "text/html", data: privateHTML))

print("Feed dialect checks passed")
