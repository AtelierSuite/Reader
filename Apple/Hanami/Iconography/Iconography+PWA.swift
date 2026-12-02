import Foundation
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

public extension Iconography {

    nonisolated func fetchHomepage(_ siteURL: URL) async -> (html: String, baseURL: URL)? {
        do {
            let (data, response) = try await Self.urlSession.data(from: siteURL)
            guard let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
                log("Icon", "failed to decode HTML from \(siteURL)")
                return nil
            }
            return (html, response.url ?? siteURL)
        } catch {
            log("Icon", "homepage fetch failed for \(siteURL): \(error.localizedDescription)")
            return nil
        }
    }

    nonisolated func fetchManifestIcon(html: String, baseURL: URL) async -> PlatformImage? {
        guard let manifestHref = extractLinkHref(from: html, rel: "manifest"),
              let manifestURL = URL(string: manifestHref, relativeTo: baseURL) else { return nil }
        return await fetchManifestIcon(from: manifestURL.absoluteURL)
    }

    /// Fetches the largest icon from a web app manifest JSON.
    nonisolated func fetchManifestIcon(from manifestURL: URL) async -> PlatformImage? {
        do {
            let (data, _) = try await Self.urlSession.data(from: manifestURL)
            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let icons = json["icons"] as? [[String: Any]] else { return nil }

            var bestIcon: (url: String, size: Int)?
            for icon in icons {
                guard let src = icon["src"] as? String else { continue }
                let size = parseIconSize(icon["sizes"] as? String)
                if size > (bestIcon?.size ?? 0) {
                    bestIcon = (src, size)
                }
            }

            guard let iconSrc = bestIcon?.url,
                  let iconURL = URL(string: iconSrc, relativeTo: manifestURL) else { return nil }

            let (iconData, _) = try await Self.urlSession.data(from: iconURL.absoluteURL)
            if let image = PlatformImage(data: iconData), image.size.width >= 64 {
                return image
            }
            return nil
        } catch {
            return nil
        }
    }

    nonisolated func fetchAppleTouchIcon(html: String, baseURL: URL) async -> PlatformImage? {
        guard let touchIconHref = extractLinkHref(from: html, rel: "apple-touch-icon"),
              let iconURL = URL(string: touchIconHref, relativeTo: baseURL),
              let (iconData, _) = try? await Self.urlSession.data(from: iconURL.absoluteURL) else {
            return nil
        }
        return PlatformImage(data: iconData)
    }

    /// Parses icon size strings like "192x192" and returns the width.
    nonisolated func parseIconSize(_ sizes: String?) -> Int {
        guard let sizes = sizes else { return 0 }
        let parts = sizes.lowercased().split(separator: "x")
        return Int(parts.first ?? "") ?? 0
    }
}
