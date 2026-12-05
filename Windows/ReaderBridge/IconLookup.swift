import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Hanami

/// Finds a site's icon the way Iconography does on Apple platforms (apple-touch-icon, then the web
/// app manifest, then the page's own icon links), and remembers the answer per domain.
enum IconLookup {

    private static let storeKey = "Windows.IconURLs"

    static func cached(domain: String) -> String?? {
        guard let stored = (UserDefaults.standard.dictionary(forKey: storeKey) as? [String: String])?[domain] else { return .none }
        return .some(stored.isEmpty ? nil : stored)
    }

    static func resolve(domain: String) async -> String? {
        let iconDomain = FeedIconAlternateDomains.iconDomain(for: domain)
        let found = await find(iconDomain: iconDomain)
        var stored = UserDefaults.standard.dictionary(forKey: storeKey) as? [String: String] ?? [:]
        stored[domain] = found?.absoluteString ?? ""
        UserDefaults.standard.set(stored, forKey: storeKey)
        log("Icon", "\(domain): \(found?.absoluteString ?? "no icon")")
        return found?.absoluteString
    }

    private static func find(iconDomain: String) async -> URL? {
        guard let site = URL(string: "https://\(iconDomain)") else { return nil }
        let homepage = await fetch(site).flatMap { data, url in
            (String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)).map { ($0, url) }
        }
        if let (html, base) = homepage, let url = link(in: html, rel: "apple-touch-icon", base: base), await isImage(url) {
            return url
        }
        if let url = URL(string: "https://\(iconDomain)/apple-touch-icon.png"), await isImage(url) {
            return url
        }
        if let (html, base) = homepage, let manifest = link(in: html, rel: "manifest", base: base),
           let url = await manifestIcon(manifest) {
            return url
        }
        if let (html, base) = homepage {
            for rel in ["icon", "shortcut icon"] {
                if let url = link(in: html, rel: rel, base: base), !url.path.lowercased().hasSuffix(".svg"), await isImage(url) {
                    return url
                }
            }
        }
        if let url = URL(string: "https://\(iconDomain)/favicon.ico"), await isImage(url) {
            return url
        }
        return nil
    }

    private static func fetch(_ url: URL) async -> (Data, URL)? {
        guard let (data, response) = try? await URLSession.shared.data(for: .sakura(url: url)),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
        return (data, response.url ?? url)
    }

    private static func isImage(_ url: URL) async -> Bool {
        guard let (data, _) = await fetch(url), data.count > 64 else { return false }
        let head = [UInt8](data.prefix(12))
        let signatures: [[UInt8]] = [[0x89, 0x50, 0x4E, 0x47], [0xFF, 0xD8, 0xFF], [0x47, 0x49, 0x46], [0x00, 0x00, 0x01, 0x00], [0x52, 0x49, 0x46, 0x46]]
        return signatures.contains { head.starts(with: $0) }
    }

    private static func manifestIcon(_ manifest: URL) async -> URL? {
        guard let (data, base) = await fetch(manifest),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let icons = json["icons"] as? [[String: Any]] else { return nil }
        let best = icons.compactMap { icon -> (String, Int)? in
            guard let src = icon["src"] as? String, !src.lowercased().hasSuffix(".svg") else { return nil }
            let size = Int((icon["sizes"] as? String)?.lowercased().split(separator: "x").first ?? "") ?? 0
            return (src, size)
        }.max { $0.1 < $1.1 }
        guard let src = best?.0, let url = URL(string: src, relativeTo: base)?.absoluteURL, await isImage(url) else { return nil }
        return url
    }

    private static func link(in html: String, rel: String, base: URL) -> URL? {
        let escaped = NSRegularExpression.escapedPattern(for: rel)
        for pattern in ["<link[^>]+rel=[\"']\(escaped)[\"'][^>]+href=[\"']([^\"']+)[\"']",
                        "<link[^>]+href=[\"']([^\"']+)[\"'][^>]+rel=[\"']\(escaped)[\"']"] {
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
               let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
               let range = Range(match.range(at: 1), in: html) {
                let href = String(html[range]).replacingOccurrences(of: "&amp;", with: "&")
                return URL(string: href, relativeTo: base)?.absoluteURL
            }
        }
        return nil
    }
}
