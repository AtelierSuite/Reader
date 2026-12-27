import Foundation
import SwiftSoup
@testable import Hanami

func check(_ condition: Bool, line: Int = #line) {
    precondition(condition, "Content extraction check failed on line \(line)")
}

func nested(_ inner: String, depth: Int, tag: String = "div") -> String {
    String(repeating: "<\(tag)>", count: depth) + inner + String(repeating: "</\(tag)>", count: depth)
}

let limit = HTMLContentExtractor.maxTraversalDepth
let pageURL = URL(string: "https://example.org/story")!

for depth in [0, limit - 1, limit, 2000] {
    let document = try SwiftSoup.parse("<p>Hello</p>" + nested("<p>World</p>", depth: depth))
    let counted = HTMLContentExtractor.paragraphCharacterCount(in: document.body()!)
    check(counted == (depth < limit ? 10 : 5))
}

let nextLink = "<a rel=\"next\" href=\"/story?page=2\">Next</a>"
for depth in [0, limit - 1, limit, 2000] {
    let found = HTMLContentExtractor.nextPageURLs(from: nested(nextLink, depth: depth), baseURL: pageURL)
    check(found.map(\.absoluteString) == (depth < limit ? ["https://example.org/story?page=2"] : []))
}

let paragraph = "<p>Reader keeps every feed in one place and shows it without clutter.</p>"
let shallow = HTMLContentExtractor.extractText(fromHTML: "<article>\(paragraph)\(paragraph)</article>", baseURL: pageURL)
check(shallow?.contains("Reader keeps every feed") == true)

let splitDepth = try SwiftSoup.parse(
    nested("<a href=\"/more\">" + nested("deep", depth: limit / 2, tag: "span") + "</a>", depth: limit - 50)
)
let walked = HTMLContentExtractor.extractTextByWalkingDOM(from: splitDepth.body()!, baseURL: pageURL)
check(!walked.text.contains("deep"))

let linked = try SwiftSoup.parse("<p>Read <a href=\"/more\">" + nested("the rest", depth: 3, tag: "span") + "</a></p>")
check(HTMLContentExtractor.extractTextByWalkingDOM(from: linked.body()!, baseURL: pageURL).text.contains("the rest"))

let overDeep = HTMLContentExtractor.extractText(
    fromHTML: "<article>\(paragraph)\(paragraph)" + nested(paragraph, depth: 5000) + "</article>",
    baseURL: pageURL
)
check(overDeep?.contains("Reader keeps every feed") == true)

func spoiler(_ inner: String) -> String {
    "<details data-spoiler><summary>Spoiler</summary>\(inner)</details>"
}
let hidden = HTMLContentExtractor.extractText(
    fromHTML: "<article>\(paragraph)\(spoiler("<p>The ending is revealed here in full.</p>"))</article>",
    baseURL: pageURL
)
check(hidden?.contains("The ending is revealed") == true)
var spoilers = "<p>Innermost</p>"
for _ in 0..<5000 {
    spoilers = spoiler(spoilers)
}
_ = HTMLContentExtractor.extractText(fromHTML: "<article>\(paragraph)\(spoilers)</article>", baseURL: pageURL)

let shareLinks = "<a href=\"https://x.com/intent/tweet?url=1\">Post</a><a href=\"https://facebook.com/sharer?u=1\">Share</a>"
let shareOnly = try SwiftSoup.parse("<div>\(shareLinks)</div>\(paragraph)")
HTMLContentExtractor.removeBottomUpNoise(from: shareOnly.body()!)
try check(!shareOnly.body()!.html().contains("intent/tweet"))
let shareAboveDeepProse = try SwiftSoup.parse("<div>\(shareLinks)\(nested(paragraph, depth: limit + 4))</div>")
HTMLContentExtractor.removeBottomUpNoise(from: shareAboveDeepProse.body()!)
try check(shareAboveDeepProse.body()!.html().contains("Reader keeps every feed"))

func reblog(of name: String, quoting inner: String, adding comment: String) -> String {
    "<p><a class=\"tumblr_blog\" href=\"https://\(name).tumblr.com\">\(name)</a>:</p>"
        + "<blockquote>\(inner)</blockquote><p>\(comment)</p>"
}
let trail = reblog(of: "second", quoting: reblog(of: "first", quoting: "<p>Original</p>", adding: "Reply"), adding: "Latest")
let flattenedTrail = TumblrReblogTrail.flattened(trail)
check(!flattenedTrail.contains("<blockquote>"))
let pieces = ["Original", "Reply", "Latest"].compactMap { flattenedTrail.range(of: $0)?.lowerBound }
check(pieces.count == 3 && pieces == pieces.sorted())

var longTrail = "<p>Original</p>"
for position in 0..<1500 {
    longTrail = reblog(of: "blog\(position)", quoting: longTrail, adding: "Reply")
}
let trailFinished = DispatchSemaphore(value: 0)
let smallStack = Thread {
    check(TumblrReblogTrail.flattened(longTrail).contains("Original"))
    trailFinished.signal()
}
smallStack.stackSize = 512 * 1024
smallStack.start()
check(trailFinished.wait(timeout: .now() + 60) == .success)
let codeLines = try SwiftSoup.parse("<pre><code><div>first</div><div><span>    second</span></div></code></pre>")
try check(HTMLContentExtractor.codeContent(of: codeLines.select("pre").first()!) == "first\n    second")
let wrapped = try SwiftSoup.parse("<p>First\nsecond<br>\nthird</p>")
let wrappedText = try HTMLContentExtractor.extractTextByWalkingDOM(from: wrapped.select("p").first()!, baseURL: nil)
check(wrappedText.text == "First second\nthird")
check(HTMLContentExtractor.youTubeVideoID(fromEmbedURL: "https://www.youtube.com/embed/videoseries?list=sample") == nil)
check(!NoiseData.selectors.isEmpty && !NoiseData.classPatterns.isEmpty)
check(ContentBlock.plainText(from: "A{{SUP}}2{{/SUP}}B{{SUB}}3{{/SUB}}") == "A2B3")
let longText = String(repeating: "日本語", count: 4100)
let chunks = MainActor.assumeIsolated { BatchSummarizer.packBatches([longText], charLimit: 6000) }
check(chunks.allSatisfy { $0.count <= 6000 } && chunks.joined() == longText)

print("Content extraction checks passed")
