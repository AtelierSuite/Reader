import Foundation
import Hanami

extension YouTubeWebSession {

    static func fetchSubscriptions() async throws -> [YouTubeSubscription] {
        try await YouTubeInnerTube.fetchSubscriptions(cookies: webCookies())
    }
}
