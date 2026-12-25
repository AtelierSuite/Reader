import Foundation
@testable import Hanami

func check(_ condition: Bool, line: Int = #line) {
    precondition(condition, "Mail provider check failed on line \(line)")
}

// 1. Provider preset detection & Microsoft unsupported detection
let iCloudPreset = MailProviderPreset.detect(forEmail: "alice@icloud.com")
check(iCloudPreset?.imapHost == "imap.mail.me.com")
check(iCloudPreset?.requiresAppPassword == true)
check(iCloudPreset?.isUnsupportedMicrosoft == false)

let gmailPreset = MailProviderPreset.detect(forEmail: "alice@gmail.com")
check(gmailPreset?.imapHost == "imap.gmail.com")
check(gmailPreset?.appPasswordURL != nil)

let yahooJapanPreset = MailProviderPreset.detect(forEmail: "alice@yahoo.co.jp")
check(yahooJapanPreset?.imapHost == "imap.mail.yahoo.co.jp")

let fastmailPreset = MailProviderPreset.detect(forEmail: "alice@fastmail.com")
check(fastmailPreset?.imapHost == "imap.fastmail.com")

let posteoPreset = MailProviderPreset.detect(forEmail: "alice@posteo.de")
check(posteoPreset?.imapHost == "posteo.de")

for microsoftEmail in ["alice@outlook.com", "bob@hotmail.com", "carol@live.jp", "dave@contoso.onmicrosoft.com"] {
    let preset = MailProviderPreset.detect(forEmail: microsoftEmail)
    check(preset?.isUnsupportedMicrosoft == true)
}

check(MailProviderPreset.detect(forEmail: "alice@selfhosted.example") == nil)

// 2. Feed URL encoding/decoding & grouping
let listTarget = MailFeedTarget.list(accountID: "acct-1", listID: "weekly.swift.org")
check(listTarget.feedURL == "mail://acct-1/list/weekly.swift.org")
check(MailFeedTarget(feedURL: listTarget.feedURL) == listTarget)
check(MailProvider.isFeedURL(listTarget.feedURL))

let senderTarget = MailFeedTarget.sender(accountID: "acct-1", address: "news@example.com")
check(MailFeedTarget(feedURL: senderTarget.feedURL) == senderTarget)
check(!Feed.isOPMLPortableURL(senderTarget.feedURL))

// 3. MIME parsing: multipart/alternative, quoted-printable, RFC 2047 UTF-8 & ISO-2022-JP
let iso2022JPHello = "日本語ニュースレター".data(using: .iso2022JP)!
let encodedSubject = "=?ISO-2022-JP?B?\(iso2022JPHello.base64EncodedString())?="
check(MIMEMessageParser.decodeEncodedWords(encodedSubject) == "日本語ニュースレター")

let rawMultipart = """
From: =?UTF-8?B?U3dpZnQgV2Vla2x5?= <news@swiftweekly.example>\r
Subject: =?UTF-8?Q?Issue_42:_Swift_6=2E2?=\r
Date: Fri, 25 Dec 2026 09:00:00 +0900\r
Message-ID: <issue-42@swiftweekly.example>\r
List-Id: "Swift Weekly" <swift-weekly.swiftweekly.example>\r
List-Unsubscribe: <https://swiftweekly.example/unsub>\r
MIME-Version: 1.0\r
Content-Type: multipart/alternative; boundary="BOUND42"\r
\r
--BOUND42\r
Content-Type: text/plain; charset=utf-8\r
\r
Plain fallback text.\r
--BOUND42\r
Content-Type: text/html; charset=utf-8\r
Content-Transfer-Encoding: quoted-printable\r
\r
<html><body>\r
<div style=3D"display:none">Hidden preheader text</div>\r
<p><a href=3D"https://click.example/r?url=3Dhttps%3A%2F%2Fswiftweekly.example%2Fissues%2F42%3Futm_source%3Dmail">View in browser</a></p>\r
<table role=3D"presentation"><tr><td><p>Welcome to Swift Weekly=21</p></td></tr></table>\r
<img src=3D"https://track.example/open.gif" width=3D"1" height=3D"1">\r
<img src=3D"https://cdn.example/hero.jpg" width=3D"600" height=3D"300">\r
<p>You received this email because you subscribed. <a href=3D"https://swiftweekly.example/unsub">Unsubscribe</a></p>\r
</body></html>\r
--BOUND42--\r
"""

let parsedMIME = MIMEMessageParser.parse(rawData: Data(rawMultipart.utf8))
check(parsedMIME.subject == "Issue 42: Swift 6.2")
check(parsedMIME.from?.name == "Swift Weekly")
check(parsedMIME.from?.address == "news@swiftweekly.example")
check(parsedMIME.listID == "swift-weekly.swiftweekly.example")
check(parsedMIME.listName == "Swift Weekly")
check(parsedMIME.messageID == "issue-42@swiftweekly.example")
check(parsedMIME.isLikelyNewsletter)
check(parsedMIME.htmlBody?.contains("Welcome to Swift Weekly!") == true)

// 4. ISO-2022-JP raw newsletter body
var iso2022Raw = Data("From: jp@example.jp\r\nSubject: Test\r\nContent-Type: text/plain; charset=ISO-2022-JP\r\n\r\n".utf8)
iso2022Raw.append(iso2022JPHello)
let parsedJP = MIMEMessageParser.parse(rawData: iso2022Raw)
check(parsedJP.plainTextBody == "日本語ニュースレター")

// 5. Newsletter HTML cleaning: remote images blocked by default, tracking pixel stripped, links unwrapped
let cleanedBlocked = NewsletterHTMLCleaner.clean(
    html: parsedMIME.htmlBody ?? "",
    loadsRemoteImages: false,
    unwrapsTrackingLinks: true
)
check(cleanedBlocked.viewInBrowserURL == "https://swiftweekly.example/issues/42")
check(!cleanedBlocked.html.contains("Hidden preheader"))
check(!cleanedBlocked.html.contains("Unsubscribe"))
check(!cleanedBlocked.html.contains("track.example"))
check(!cleanedBlocked.html.contains("cdn.example/hero.jpg"))
check(!cleanedBlocked.html.contains("<table"))
check(cleanedBlocked.html.contains("Welcome to Swift Weekly!"))
check(cleanedBlocked.leadImageURL == nil)

let cleanedWithImages = NewsletterHTMLCleaner.clean(
    html: parsedMIME.htmlBody ?? "",
    loadsRemoteImages: true,
    unwrapsTrackingLinks: true
)
check(!cleanedWithImages.html.contains("track.example"))
check(cleanedWithImages.html.contains("cdn.example/hero.jpg"))
check(cleanedWithImages.leadImageURL == "https://cdn.example/hero.jpg")

// 6. Article item & newsletter grouping
let articleItem = MailProvider.articleItem(
    from: parsedMIME,
    uid: 10,
    accountID: "acct-1",
    loadsRemoteImages: false,
    unwrapsTrackingLinks: true
)
check(articleItem.url == "https://swiftweekly.example/issues/42")
check(articleItem.title == "Issue 42: Swift 6.2")
check(articleItem.data.content?.contains("Welcome to Swift Weekly!") == true)

let discovered = MailProvider.groupDiscoveredNewsletters(from: [Data(rawMultipart.utf8)], accountID: "acct-1")
check(discovered.count == 1)
check(discovered[0].title == "Swift Weekly")
check(discovered[0].feedURL == "mail://acct-1/list/swift-weekly.swiftweekly.example")

// 7. IMAP protocol helpers
check(IMAPClient.sequenceSet(from: [1, 2, 3, 5, 8, 9]) == "1:3,5,8:9")
check(IMAPClient.trailingLiteralSize(in: "* 4 FETCH (UID 102 BODY[] {4096}") == 4096)
check(IMAPClient.extractUID(from: "* 4 FETCH (UID 102 BODY[] {4096}") == 102)
check(IMAPClient.quotedString("a\"b\\c") == "\"a\\\"b\\\\c\"")

print("Mail provider checks passed")
