import Foundation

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
        guard let request = await authorizedInnerTubeRequest(
            endpoint: "account/account_menu",
            body: ["context": innerTubeClientContext]
        ),
              let (data, response) = try? await URLSession.shared.data(for: request),
              let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 200,
              let account = parseAccountMenuResponse(data) else {
            return cachedSignedInAccount
        }

        UserDefaults.standard.set(account, forKey: accountCacheKey)
        return account
    }

    private static func parseAccountMenuResponse(_ data: Data) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let actions = root["actions"] as? [[String: Any]] else {
            return nil
        }

        for action in actions {
            guard let openPopupAction = action["openPopupAction"] as? [String: Any],
                  let popup = openPopupAction["popup"] as? [String: Any],
                  let menuRenderer = popup["multiPageMenuRenderer"] as? [String: Any],
                  let header = menuRenderer["header"] as? [String: Any],
                  let accountHeader = header["activeAccountHeaderRenderer"] as? [String: Any] else {
                continue
            }

            if let handle = extractYouTubeText(accountHeader["channelHandle"]), !handle.isEmpty {
                return handle.hasPrefix("@") ? handle : "@\(handle)"
            }
            if let email = extractYouTubeText(accountHeader["email"]), !email.isEmpty {
                return email
            }
            if let accountName = extractYouTubeText(accountHeader["accountName"]), !accountName.isEmpty {
                return accountName
            }
        }
        return nil
    }
}
