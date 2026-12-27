import Foundation

public extension URLSession {

    /// Downloaded images are persisted in the SQLite image cache, so this
    /// session skips URLCache to avoid writing every image to disk twice.
    nonisolated static let sakuraImages: URLSession = {
        let configuration = URLSessionConfiguration.default
        #if DEBUG && ATELIER_SCREENSHOTS && (targetEnvironment(simulator) || os(macOS))
        configuration.protocolClasses = [ScreenshotNetwork.self]
        #endif
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: configuration)
    }()
}
