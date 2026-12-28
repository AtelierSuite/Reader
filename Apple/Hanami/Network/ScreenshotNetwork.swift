#if DEBUG && ATELIER_SCREENSHOTS && (targetEnvironment(simulator) || os(macOS))
import Foundation

public nonisolated final class ScreenshotNetwork: URLProtocol, @unchecked Sendable {
    public override class func canInit(with request: URLRequest) -> Bool {
        ["http", "https"].contains(request.url?.scheme?.lowercased() ?? "")
    }

    public override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    public override func startLoading() {
        client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
    }

    public override func stopLoading() {}
}
#endif
