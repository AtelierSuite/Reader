import Foundation
import Hanami
import WebKit

extension YouTubeWebSession {

    static func webCookies() async -> [HTTPCookie] {
        await WKWebsiteDataStore.default().httpCookieStore.allCookies()
    }
}
