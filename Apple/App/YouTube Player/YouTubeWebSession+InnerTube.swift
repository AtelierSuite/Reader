import CryptoKit
import Foundation
import Hanami
import WebKit

extension YouTubeWebSession {

    static let youtubeOrigin = "https://www.youtube.com"
    static var innerTubeClientContext: [String: Any] {
        [
            "client": ["clientName": "WEB", "clientVersion": "2.20250101.00.00"]
        ]
    }

    static func authorizedInnerTubeRequest(endpoint: String, body: [String: Any]) async -> URLRequest? {
        let cookies = await WKWebsiteDataStore.default().httpCookieStore.allCookies()
        let youtubeCookies = cookies.filter { $0.domain.lowercased().hasSuffix("youtube.com") }
        guard let sapisid = youtubeCookies.first(where: { $0.name == "SAPISID" })?.value
                ?? youtubeCookies.first(where: { $0.name == "__Secure-3PAPISID" })?.value,
              let url = URL(string: "\(youtubeOrigin)/youtubei/v1/\(endpoint)"),
              let httpBody = try? JSONSerialization.data(withJSONObject: body) else {
            return nil
        }

        let timestamp = Int(Date().timeIntervalSince1970)
        var authorization = ["SAPISIDHASH \(timestamp)_\(sapisidHash(sapisid, timestamp: timestamp))"]
        if let firstParty = youtubeCookies.first(where: { $0.name == "__Secure-1PAPISID" })?.value {
            authorization.append("SAPISID1PHASH \(timestamp)_\(sapisidHash(firstParty, timestamp: timestamp))")
        }
        if let thirdParty = youtubeCookies.first(where: { $0.name == "__Secure-3PAPISID" })?.value {
            authorization.append("SAPISID3PHASH \(timestamp)_\(sapisidHash(thirdParty, timestamp: timestamp))")
        }

        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue(authorization.joined(separator: " "), forHTTPHeaderField: "Authorization")
        request.setValue("0", forHTTPHeaderField: "X-Goog-AuthUser")
        request.setValue(youtubeOrigin, forHTTPHeaderField: "Origin")
        request.setValue("\(youtubeOrigin)/", forHTTPHeaderField: "Referer")
        request.setValue(youtubeOrigin, forHTTPHeaderField: "X-Origin")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(sakuraUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(
            HTTPCookie.requestHeaderFields(with: youtubeCookies)["Cookie"],
            forHTTPHeaderField: "Cookie"
        )
        request.httpShouldHandleCookies = false
        request.httpBody = httpBody
        return request
    }

    static func extractYouTubeText(_ object: Any?) -> String? {
        guard let dictionary = object as? [String: Any] else { return nil }
        if let simpleText = dictionary["simpleText"] as? String {
            let trimmed = simpleText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        if let runs = dictionary["runs"] as? [[String: Any]] {
            let combined = runs.compactMap { $0["text"] as? String }.joined()
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !combined.isEmpty { return combined }
        }
        return nil
    }

    private static func sapisidHash(_ value: String, timestamp: Int) -> String {
        Insecure.SHA1.hash(data: Data("\(timestamp) \(value) \(youtubeOrigin)".utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }
}
