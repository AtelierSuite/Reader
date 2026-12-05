import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Hanami

/// Finds a feed's icon the way Iconography does on Apple platforms: a profile photo for profile feeds,
/// otherwise the site's apple-touch-icon, web app manifest or icon links. Answers are kept per key.
enum IconLookup {

    private static let storeKey = "Windows.IconURLs"

    /// The Mastodon home timeline always shows the Fediverse logo, as on Apple platforms.
    static func usesServiceIcon(_ feed: Feed) -> Bool {
        MastodonProvider.isFeedURL(feed.url)
    }

    static func usesFediverseFallback(_ feed: Feed) -> Bool {
        feed.isFediverseFeed || usesServiceIcon(feed)
    }

    static func isProfileBased(_ feed: Feed) -> Bool {
        if feed.isFediverseFeed { return true }
        let host = feed.domain.lowercased()
        let profileHosts = ["youtube.com", "youtu.be", "bsky.app", "instagram.com", "x.com", "twitter.com", "reddit.com", "note.com"]
        if profileHosts.contains(where: { host == $0 || host.hasSuffix(".\($0)") }) { return true }
        if host == "netflix.com" || host == "www.netflix.com" || host == "podcasts.apple.com" { return true }
        if SubstackProvider.isSubstackPublicationHost(host) || PixelfedProvider.isPixelfedHost(host) { return true }
        if DisplayStyleSetDomains.style(for: host) == .feed { return true }
        guard let url = URL(string: feed.siteURL) else { return false }
        return url.path.hasPrefix("/@") || PodcastLinkResolver.showReference(for: url) != nil
    }

    /// Profile feeds are looked up by their page, everything else by domain.
    static func key(for feed: Feed) -> String {
        guard isProfileBased(feed), let url = URL(string: feed.siteURL), let host = url.host else { return feed.domain }
        if let reference = PodcastLinkResolver.showReference(for: url) {
            return "podcasts.apple.com/podcast/id\(reference.showID)"
        }
        return url.path.isEmpty ? host : host + url.path
    }

    static func cached(feed: Feed) -> String?? {
        guard let stored = (UserDefaults.standard.dictionary(forKey: storeKey) as? [String: String])?[key(for: feed)] else { return .none }
        return .some(stored.isEmpty ? nil : stored)
    }

    static func resolve(feed: Feed) async -> String? {
        let key = key(for: feed)
        var found: URL?
        if isProfileBased(feed) {
            found = await profileAvatar(siteURL: feed.siteURL)
        }
        if found == nil, !usesFediverseFallback(feed) {
            found = await find(iconDomain: FeedIconAlternateDomains.iconDomain(for: feed.domain))
        }
        var stored = UserDefaults.standard.dictionary(forKey: storeKey) as? [String: String] ?? [:]
        stored[key] = found?.absoluteString ?? ""
        UserDefaults.standard.set(stored, forKey: storeKey)
        log("Icon", "\(key): \(found?.absoluteString ?? "no icon")")
        return found?.absoluteString
    }

    private static func profileAvatar(siteURL: String) async -> URL? {
        guard let url = URL(string: siteURL) else { return nil }
        if let artwork = await PodcastLinkResolver.artworkURL(for: url), await isImage(artwork) {
            return artwork
        }
        if let provider = FeedProviderRegistry.metadataFetcher(forSiteURL: url) {
            if let icon = await provider.fetchMetadata(for: url)?.iconURL, await isImage(icon) {
                return icon
            }
            if let fallback = provider.fallbackIconURL, await isImage(fallback) {
                return fallback
            }
        }
        guard let (data, base) = await fetch(url), let html = String(data: data, encoding: .utf8),
              let image = meta(in: html, property: "og:image").flatMap({ URL(string: $0, relativeTo: base)?.absoluteURL }),
              await isImage(image) else { return nil }
        return image
    }

    private static func meta(in html: String, property: String) -> String? {
        for pattern in ["<meta[^>]+property=\"\(property)\"[^>]+content=\"([^\"]+)\"",
                        "<meta[^>]+content=\"([^\"]+)\"[^>]+property=\"\(property)\""] {
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
               let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
               let range = Range(match.range(at: 1), in: html) {
                return String(html[range]).replacingOccurrences(of: "&amp;", with: "&")
            }
        }
        return nil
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
