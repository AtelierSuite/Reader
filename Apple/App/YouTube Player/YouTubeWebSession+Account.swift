import Foundation
import Hanami

extension YouTubeWebSession {

    private static let accountCacheKey = "YouTubePlayerView.signedInAccount"

    static var cachedSignedInAccount: String? {
        let stored = UserDefaults.standard.string(forKey: accountCacheKey)
        guard let stored, !stored.isEmpty else { return nil }
        return stored
    }

    static func clearCachedSignedInAccount() {
        UserDefaults.standard.removeObject(forKey: accountCacheKey)
    }

    static func fetchSignedInAccount() async -> String? {
        guard let account = await YouTubeInnerTube.fetchAccount(cookies: webCookies()) else {
            return cachedSignedInAccount
        }
        UserDefaults.standard.set(account, forKey: accountCacheKey)
        return account
    }
}
