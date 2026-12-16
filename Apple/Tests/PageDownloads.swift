import Foundation
@testable import Hanami

func check(_ condition: Bool, line: Int = #line) {
    precondition(condition, "Page download check failed on line \(line)")
}

final class PageFixture: URLProtocol, @unchecked Sendable {

    static let limit = URLSession.maximumPageBytes

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url else { return }
        let page = url.lastPathComponent
        let mimeTypes = ["pdf": "application/pdf", "video": "video/mp4", "image": "IMAGE/PNG"]
        let declaredLengths = ["declared-large": Self.limit + 1, "declared-exact": Self.limit]
        let bodyLengths = ["streamed-large": Self.limit + 1, "declared-exact": Self.limit]
        let labelled = URLResponse(
            url: url,
            mimeType: mimeTypes[page] ?? "text/html",
            expectedContentLength: declaredLengths[page] ?? -1,
            textEncodingName: nil
        )
        let unlabelled = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
        let response = page == "unlabelled" ? unlabelled ?? labelled : labelled
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(count: bodyLengths[page] ?? 10))
        client?.urlProtocolDidFinishLoading(self)
    }
}

let configuration = URLSessionConfiguration.ephemeral
configuration.protocolClasses = [PageFixture.self]
let session = URLSession(configuration: configuration)

func loadedBytes(_ page: String) async -> Int? {
    let request = URLRequest(url: URL(string: "https://fixture.invalid/\(page)")!)
    do {
        return try await session.pageData(for: request).0.count
    } catch let error as URLError {
        check(error.code == .dataLengthExceedsMaximum)
        return nil
    } catch {
        preconditionFailure("Unexpected page download error: \(error)")
    }
}

check(await loadedBytes("html") == 10)
check(await loadedBytes("unlabelled") == 10)
check(await loadedBytes("declared-exact") == PageFixture.limit)
check(await loadedBytes("pdf") == nil)
check(await loadedBytes("video") == nil)
check(await loadedBytes("image") == nil)
check(await loadedBytes("declared-large") == nil)
check(await loadedBytes("streamed-large") == nil)
print("Page download checks passed")
