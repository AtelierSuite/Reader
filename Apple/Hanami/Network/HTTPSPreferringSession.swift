import Foundation

public final class HTTPSPreferringSession: @unchecked Sendable {

    public static let shared = HTTPSPreferringSession()

    private let session: URLSession

    private init() {
        let configuration = URLSessionConfiguration.default
        #if DEBUG && ATELIER_SCREENSHOTS && (targetEnvironment(simulator) || os(macOS))
        configuration.protocolClasses = [ScreenshotNetwork.self]
        #endif
        configuration.timeoutIntervalForResource = 300
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        self.session = URLSession(
            configuration: configuration,
            delegate: HTTPSRedirectDelegate(),
            delegateQueue: queue
        )
    }

    public func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        try await session.data(for: HTTPSRedirectDelegate.upgradeIfNeeded(request))
    }

    public func pageData(for request: URLRequest) async throws -> (Data, URLResponse) {
        try await session.pageData(for: HTTPSRedirectDelegate.upgradeIfNeeded(request))
    }

    #if canImport(Darwin)
    public func bytes(for request: URLRequest) async throws -> (URLSession.AsyncBytes, URLResponse) {
        try await session.bytes(for: HTTPSRedirectDelegate.upgradeIfNeeded(request))
    }
    #endif
}

private final class HTTPSRedirectDelegate: NSObject, URLSessionTaskDelegate {

    nonisolated func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(Self.upgradeIfNeeded(request))
    }

    nonisolated static func upgradeIfNeeded(_ request: URLRequest) -> URLRequest {
        guard let url = request.url, url.scheme?.lowercased() == "http",
              let upgraded = httpsURL(from: url) else { return request }
        log("HTTPSPreferringSession", "upgraded \(url.absoluteString) -> \(upgraded.absoluteString)")
        var modified = request
        modified.url = upgraded
        if let host = upgraded.host,
           let referer = URL(string: "https://\(host)/") {
            modified.setValue(referer.absoluteString, forHTTPHeaderField: "Referer")
        }
        return modified
    }

    private nonisolated static func httpsURL(from url: URL) -> URL? {
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.scheme = "https"
        return components?.url
    }
}

public extension URL {
    nonisolated var readerHTTPSAddress: URL {
        guard scheme?.lowercased() == "http",
              var components = URLComponents(url: self, resolvingAgainstBaseURL: false) else { return self }
        components.scheme = "https"
        if components.port == 80 { components.port = nil }
        return components.url ?? self
    }
}
