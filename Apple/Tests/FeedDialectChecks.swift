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

// Misskey feeds disallowed detection (#452)
check(MisskeyDialect.isProfileFeedPath("/@alice.rss"))
check(MisskeyDialect.isProfileFeedPath("/@alice@remote.example.rss"))
check(!MisskeyDialect.isProfileFeedPath("/@alice"))
check(!MisskeyDialect.isProfileFeedPath("/@.rss"))
check(!MisskeyDialect.isProfileFeedPath("/@alice/notes.rss"))
check(MisskeyDialect.isMisskeySoftwareName("misskey"))
check(MisskeyDialect.isMisskeySoftwareName("sharkey"))
check(!MisskeyDialect.isMisskeySoftwareName("mastodon"))
check(MisskeyDialect.isMisskeyMetaResponse(statusCode: 200, data: Data("{\"maxNoteTextLength\":3000,\"version\":\"2024.1\"}".utf8)))
check(!MisskeyDialect.isMisskeyMetaResponse(statusCode: 404, data: Data("{\"maxNoteTextLength\":3000}".utf8)))
check(!MisskeyDialect.isMisskeyMetaResponse(statusCode: 200, data: Data("{\"hello\":\"world\"}".utf8)))

// Lemmy scores, comment counts, and private instance detection (#450)
check(LemmyDialect.isPrivateSiteResponse(
    statusCode: 200,
    data: Data("{\"site_view\":{\"local_site\":{\"private_instance\":true}}}".utf8)
))
check(!LemmyDialect.isPrivateSiteResponse(
    statusCode: 200,
    data: Data("{\"site_view\":{\"local_site\":{\"private_instance\":false}}}".utf8)
))
check(LemmyDialect.isPrivateSiteResponse(
    statusCode: 400,
    data: Data("{\"error\":\"not_logged_in\"}".utf8)
))
let lemmyDescription = "submitted by <a href=\"https://lemmy.ml/u/alice\">alice</a> to <a href=\"https://lemmy.ml/c/swift\">swift</a><br>479 points | <a href=\"https://lemmy.ml/post/123\">94 comments</a><br><a href=\"https://swift.org\">https://swift.org</a>"
let rawLemmy = ParsedArticle(
    title: "Swift 6",
    url: "https://lemmy.ml/post/123",
    author: "https://lemmy.ml/u/alice",
    summary: nil,
    content: nil,
    imageURL: nil,
    publishedDate: nil,
    descriptionHTML: lemmyDescription
)
let refinedLemmy = LemmyDialect.refine(rawLemmy, feedURL: URL(string: "https://lemmy.ml/feeds/c/swift.xml")!)
check(refinedLemmy.score == 479)
check(refinedLemmy.commentCount == 94)
check(refinedLemmy.author == "alice@lemmy.ml")

// Letterboxd watched entry filtering (#454)
check(LetterboxdDialect.isFeedURL("https://letterboxd.com/alice/rss/"))
check(!LetterboxdDialect.isFeedURL("https://example.com/alice/rss/"))
let watchedEntry = ParsedArticle(
    title: "Dune, 2021",
    url: "https://letterboxd.com/alice/film/dune/",
    sourceFields: ["guid": "letterboxd-watch-12345"]
)
let reviewEntry = ParsedArticle(
    title: "Dune, 2021 - ★★★★",
    url: "https://letterboxd.com/alice/film/dune/1/",
    sourceFields: ["guid": "letterboxd-review-67890"]
)
check(LetterboxdDialect.isWatchedEntry(watchedEntry))
check(!LetterboxdDialect.isWatchedEntry(reviewEntry))
let testFeedID: Int64 = 987654
let watchedKey = LetterboxdDialect.hidesWatchedKey(forFeedID: testFeedID)
UserDefaults.standard.set(true, forKey: watchedKey)
let sampleLetterboxdFeed = ParsedFeed(
    title: "Letterboxd",
    siteURL: "https://letterboxd.com/alice/",
    description: "",
    articles: [watchedEntry, reviewEntry]
)
let enrichSemaphore = DispatchSemaphore(value: 0)
nonisolated(unsafe) var enrichedArticlesCount = 0
Task {
    let enriched = await LetterboxdDialect.enrich(
        sampleLetterboxdFeed,
        feedURL: URL(string: "https://letterboxd.com/alice/rss/")!,
        feedID: testFeedID
    )
    enrichedArticlesCount = enriched.articles.count
    enrichSemaphore.signal()
}
check(enrichSemaphore.wait(timeout: .now() + 5) == .success)
check(enrichedArticlesCount == 1)
UserDefaults.standard.removeObject(forKey: watchedKey)

// Letterboxd portrait poster & film metadata (#441)
check(LetterboxdDialect.isPortraitPosterURL("https://a.ltrbxd.com/resized/film-poster/1/2/3/foo-0-600-0-900-crop.jpg"))
check(!LetterboxdDialect.isPortraitPosterURL("https://a.ltrbxd.com/resized/sm/upload/bar-0-1200-0-675-crop.jpg"))
let letterboxdRaw = ParsedArticle(
    title: "Dune: Part Two, 2024 - ★★★★½",
    url: "https://letterboxd.com/alice/film/dune-part-two/",
    sourceFields: [
        "letterboxd:filmTitle": "Dune: Part Two",
        "letterboxd:filmYear": "2024",
        "letterboxd:memberRating": "4.5",
        "letterboxd:memberLike": "Yes",
        "letterboxd:rewatch": "Yes",
        "letterboxd:watchedDate": "2026-03-14"
    ],
    descriptionHTML: "<p><img src=\"https://a.ltrbxd.com/resized/film-poster/dune-0-600-0-900-crop.jpg\"/></p><p>Monumental sound and scale.</p>"
)
let refinedLetterboxd = LetterboxdDialect.refine(letterboxdRaw, feedURL: URL(string: "https://letterboxd.com/alice/rss/")!)
check(refinedLetterboxd.filmMetadata?.filmTitle == "Dune: Part Two")
check(refinedLetterboxd.filmMetadata?.filmYear == "2024")
check(refinedLetterboxd.filmMetadata?.formattedStars == "★★★★½")
check(refinedLetterboxd.filmMetadata?.formattedBadges == "★★★★½ ♥ ↻")
check(refinedLetterboxd.imageURL == "https://a.ltrbxd.com/resized/film-poster/dune-0-600-0-900-crop.jpg")
check(refinedLetterboxd.content == "<p>Monumental sound and scale.</p>")

// Misskey multi-file attachments, video player, sensitive spoiler, and empty-text titles (#451)
let imageOnlyMisskey = ParsedArticle(
    title: "New note by Alice",
    url: "https://misskey.io/notes/abc123",
    author: "Alice",
    descriptionHTML: "<p></p>"
)
let refinedMisskeyEmpty = MisskeyDialect.refine(imageOnlyMisskey, feedURL: URL(string: "https://misskey.io/@alice.rss")!)
check(refinedMisskeyEmpty.title == "Post by Alice")

let noteDetail = MisskeyNoteDetail(
    id: "abc123",
    text: nil,
    cw: nil,
    emojis: nil,
    files: [
        MisskeyDriveFile(id: "1", type: "image/jpeg", url: "https://files.misskey.io/1.jpg", thumbnailUrl: "https://files.misskey.io/1t.jpg", isSensitive: false, comment: "First", properties: nil),
        MisskeyDriveFile(id: "2", type: "image/png", url: "https://files.misskey.io/2.png", thumbnailUrl: "https://files.misskey.io/2t.png", isSensitive: true, comment: "Second", properties: nil),
        MisskeyDriveFile(id: "3", type: "video/mp4", url: "https://files.misskey.io/clip.mp4", thumbnailUrl: "https://files.misskey.io/clip.jpg", isSensitive: false, comment: nil, properties: MisskeyFileProperties(width: 1280, height: 720))
    ],
    reactions: nil,
    renoteCount: 2,
    repliesCount: 1,
    user: MisskeyNoteUser(name: "Alice", username: "alice", host: nil, emojis: nil)
)
let enrichedMisskey = MisskeyNoteAPI.apply(detail: noteDetail, to: refinedMisskeyEmpty)
check(enrichedMisskey.carouselImageURLs == ["https://files.misskey.io/1.jpg", "https://files.misskey.io/2.png"])
check(enrichedMisskey.imageURL == "https://files.misskey.io/1.jpg")
check(enrichedMisskey.content?.contains("<video src=\"https://files.misskey.io/clip.mp4\" width=\"1280\" height=\"720\"></video>") == true)
check(enrichedMisskey.content?.contains("class=\"sakura-spoiler\"") == true)
check(enrichedMisskey.summary?.contains("{{SPOILER}}") == true)
let extractedVideo = HTMLContentExtractor.extractText(
    fromHTML: "<article><p>Clip:</p><video src=\"https://files.misskey.io/clip.mp4\" width=\"1280\" height=\"720\"></video></article>",
    baseURL: URL(string: "https://misskey.io/notes/abc123")!
)
check(extractedVideo?.contains("{{VIDEO}}https://files.misskey.io/clip.mp4|1.7778{{/VIDEO}}") == true)

// Misskey custom emoji resolution (#440)
let sampleEmojis = [
    "blobcat": "https://misskey.io/files/blobcat.png",
    "wave@other.example": "https://other.example/files/wave.webp"
]
check(MisskeyEmojiStore.lookupURL(forShortcode: ":blobcat:", in: sampleEmojis) == "https://misskey.io/files/blobcat.png")
check(MisskeyEmojiStore.lookupURL(forShortcode: ":blobcat@.:", in: sampleEmojis) == "https://misskey.io/files/blobcat.png")
check(MisskeyEmojiStore.lookupURL(forShortcode: ":wave@other.example:", in: sampleEmojis) == "https://other.example/files/wave.webp")
check(MisskeyEmojiStore.lookupURL(forShortcode: ":missing:", in: sampleEmojis) == nil)

let resolvedInline = MisskeyEmojiStore.resolveInlineMarkup("Hi :blobcat: :wave@other.example: :unknown:", emojis: sampleEmojis)
check(resolvedInline.contains("{{INLINEIMG}}https://misskey.io/files/blobcat.png|:blobcat:{{/INLINEIMG}}"))
check(resolvedInline.contains("{{INLINEIMG}}https://other.example/files/wave.webp|:wave@other.example:{{/INLINEIMG}}"))
check(!resolvedInline.contains(":unknown:"))

let resolvedHTML = MisskeyEmojiStore.resolveHTML(
    "<p><a href=\"https://example.com/:blobcat:\">Hello :blobcat:</a> :missing:</p>",
    emojis: sampleEmojis
)
check(resolvedHTML.contains("href=\"https://example.com/:blobcat:\""))
check(resolvedHTML.contains("<img class=\"emoji\" src=\"https://misskey.io/files/blobcat.png\" alt=\":blobcat:\">"))
check(!resolvedHTML.contains(":missing:"))

let emojiOnlyDetail = MisskeyNoteDetail(
    id: "emoji1",
    text: ":blobcat:",
    cw: nil,
    emojis: ["blobcat": "https://misskey.io/files/blobcat.png"],
    files: nil,
    reactions: nil,
    renoteCount: nil,
    repliesCount: nil,
    user: MisskeyNoteUser(
        name: "Alice :blobcat:",
        username: "alice",
        host: nil,
        emojis: ["blobcat": "https://misskey.io/files/blobcat.png"]
    )
)
let emojiEnriched = MisskeyNoteAPI.apply(detail: emojiOnlyDetail, to: refinedMisskeyEmpty, serverEmojis: [:])
check(emojiEnriched.title.contains("{{INLINEIMG}}https://misskey.io/files/blobcat.png|:blobcat:{{/INLINEIMG}}"))
check(emojiEnriched.author?.contains("{{INLINEIMG}}https://misskey.io/files/blobcat.png|:blobcat:{{/INLINEIMG}}") == true)
check(emojiEnriched.content?.contains("<img class=\"emoji\" src=\"https://misskey.io/files/blobcat.png\"") == true)

// Hatena Bookmark comments on any Japanese feed (#453)
let japaneseFeed = Feed(
    id: 101,
    title: "日本のニュース",
    url: "https://example.co.jp/feed.xml",
    siteURL: "https://example.co.jp",
    feedDescription: "",
    iconURL: nil,
    lastFetched: nil,
    category: nil,
    isPodcast: false,
    isMuted: false,
    customIconURL: nil,
    acronymIcon: nil,
    isTitleCustomized: false,
    isFediverse: false,
    syncID: nil
)
let englishFeed = Feed(
    id: 102,
    title: "Tech Blog",
    url: "https://example.com/feed.xml",
    siteURL: "https://example.com",
    feedDescription: "Software engineering articles",
    iconURL: nil,
    lastFetched: nil,
    category: nil,
    isPodcast: false,
    isMuted: false,
    customIconURL: nil,
    acronymIcon: nil,
    isTitleCustomized: false,
    isFediverse: false,
    syncID: nil
)
let japaneseArticle = Article(id: 1, feedID: 101, title: "Swift 6の新機能", url: "https://example.co.jp/posts/1")
let englishArticle = Article(id: 2, feedID: 102, title: "Swift 6 Features", url: "https://example.com/posts/2")
let zennArticle = Article(id: 3, feedID: 101, title: "Zennの記事", url: "https://zenn.dev/alice/articles/abcdef123456")

UserDefaults.standard.removeObject(forKey: HatenaBookmarkCommentsProvider.showCommentsEverywhereKey)
check(HatenaBookmarkCommentsProvider.commentsURL(for: japaneseArticle, in: japaneseFeed) == nil)

UserDefaults.standard.set(true, forKey: HatenaBookmarkCommentsProvider.showCommentsEverywhereKey)
check(HatenaBookmarkCommentsProvider.commentsURL(for: japaneseArticle, in: japaneseFeed)?.absoluteString == "https://b.hatena.ne.jp/entry/s/example.co.jp/posts/1")
check(HatenaBookmarkCommentsProvider.commentsURL(for: englishArticle, in: englishFeed) == nil)
check(FeedProviderRegistry.commentsProvider(for: zennArticle, in: japaneseFeed)?.providerID == ZennCommentsProvider.providerID)
check(FeedProviderRegistry.commentsProvider(for: japaneseArticle, in: japaneseFeed)?.providerID == HatenaBookmarkCommentsProvider.providerID)
UserDefaults.standard.removeObject(forKey: HatenaBookmarkCommentsProvider.showCommentsEverywhereKey)

let feedXML = """
    <feed xmlns="http://www.w3.org/2005/Atom" xmlns:media="http://search.yahoo.com/mrss/">
    <entry><title>Caf&amp;eacute;</title><link href="https://example.org/item"/>
    <source><title>Source</title><link href="https://example.org/other"/></source>
    <summary>Summary</summary><media:description>Caption</media:description>
    <media:content medium="video" type="video/mp4" url="https://example.org/movie.mp4"/>
    </entry></feed>
    """
let parsedEntry = RSSParser().parse(data: Data(feedXML.utf8))?.articles.first
check(parsedEntry?.title == "Café")
check(parsedEntry?.url == "https://example.org/item")
check(parsedEntry?.summary == "Summary")
check(parsedEntry?.imageURL == nil)
let datedFeed = """
    <rss><channel><item><title>Sample</title><link>https://example.org/item</link>
    <pubDate>02 Jan 2026 10:00:00 GMT</pubDate></item></channel></rss>
    """
check(RSSParser().parse(data: Data(datedFeed.utf8))?.articles.first?.publishedDate != nil)
let responsive = #"<img srcset="https://example.org/a.jpg 400w, https://example.org/fit,wide/b.jpg 800w">"#
check(RSSParser().extractImageFromHTML(responsive) == "https://example.org/fit,wide/b.jpg")
check(GoogleTakeoutCSVParser.parseRows(from: "title,id\r\n\"A,B\",1\r\n") == [["title", "id"], ["A,B", "1"]])
check(TimedTextCueParser.cues(from: "WEBVTT\r\n\r\n00:00:00.000 --> 00:00:01.000\r\nHello\r\n").first?.text == "Hello")
check(!BlueskyModeration.matches("art", in: "start a party"))
check(BlueskyModeration.matches("art", in: "art!"))
check(BlueskyModeration.matches("映画", in: "映画館"))
check(BookmarkAutoTagger.suggestedTags(title: "Linux studios", url: "").isEmpty)
check(BookmarkAutoTagger.suggestedTags(title: "iOS", url: "").contains("Apple"))
let insecureAddress = URL(string: "http://example.org:80/reader?a=b")!
check(insecureAddress.readerHTTPSAddress.absoluteString == "https://example.org/reader?a=b")

print("Feed dialect checks passed")
