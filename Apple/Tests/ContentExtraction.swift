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

let deepDocument = try SwiftSoup.parse(nested("<a href=\"/more\">" + nested("deep", depth: 3000, tag: "span") + "</a>", depth: 3000))
let walked = HTMLContentExtractor.extractTextByWalkingDOM(from: deepDocument.body()!, baseURL: pageURL)
check(!walked.text.contains("deep"))

let linked = try SwiftSoup.parse("<p>Read <a href=\"/more\">" + nested("the rest", depth: 3, tag: "span") + "</a></p>")
check(HTMLContentExtractor.extractTextByWalkingDOM(from: linked.body()!, baseURL: pageURL).text.contains("the rest"))

_ = HTMLContentExtractor.extractText(
    fromHTML: "<article>\(paragraph)" + nested(paragraph, depth: 5000) + "</article>",
    baseURL: pageURL
)
print("Content extraction checks passed")
