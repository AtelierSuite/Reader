#if !canImport(Darwin)
import Foundation

/// Cookies kept as JSON, since swift-corelibs Foundation can't keyed-archive `HTTPCookie`.
nonisolated enum PortableCookieCoding {

    private struct Entry: Codable {
        let name: String
        let value: String
        let domain: String
        let path: String
        let secure: Bool
        let httpOnly: Bool
        let expires: Date?
    }

    static func encode(_ cookies: [HTTPCookie]) throws -> Data {
        try JSONEncoder().encode(cookies.map {
            Entry(name: $0.name, value: $0.value, domain: $0.domain, path: $0.path,
                  secure: $0.isSecure, httpOnly: $0.isHTTPOnly, expires: $0.expiresDate)
        })
    }

    static func decode(_ data: Data) throws -> [HTTPCookie] {
        try JSONDecoder().decode([Entry].self, from: data).compactMap { entry in
            var properties: [HTTPCookiePropertyKey: Any] = [
                .name: entry.name, .value: entry.value, .domain: entry.domain, .path: entry.path,
            ]
            if entry.secure { properties[.secure] = "TRUE" }
            if entry.httpOnly { properties[HTTPCookiePropertyKey("HttpOnly")] = "TRUE" }
            if let expires = entry.expires { properties[.expires] = expires }
            return HTTPCookie(properties: properties)
        }
    }
}
#endif
