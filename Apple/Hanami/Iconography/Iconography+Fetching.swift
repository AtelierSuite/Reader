import FaviconFinder
import Foundation
import SwiftSoup
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

public extension Iconography {

    /// No icon is shown larger than this, so bigger artwork is shrunk before it is kept.
    private static var maxStoredPixelSize: CGFloat { 256 }

    func cache(_ fetchedImage: PlatformImage, cacheKey: String, filePath: URL) -> PlatformImage {
        var image = fetchedImage
        var pngData = fetchedImage.pngData()
        if let cgImage = fetchedImage.cgImage,
           CGFloat(max(cgImage.width, cgImage.height)) > Self.maxStoredPixelSize,
           let sourceData = pngData,
           let downsampled = ImageDownsampler.downsample(sourceData, maxPixelSize: Self.maxStoredPixelSize) {
            image = downsampled
            pngData = downsampled.pngData()
        }
        if let pngData {
            try? pngData.write(to: filePath)
        }
        attachDerivedMetrics(cacheKey: cacheKey, to: image)
        memoryCache[cacheKey] = image
        forgetFailedLookup(cacheKey)
        return image
    }

    func fetchAndCacheIcon(
        for domain: String, siteURL: String? = nil,
        cacheKey: String, filePath: URL
    ) async -> PlatformImage? {
        log("Icon", "Fetching icon for domain: \(domain), cacheKey: \(cacheKey)")

        if Self.isProfileBased(domain: domain, siteURL: siteURL), let siteURL = siteURL,
           let image = await fetchProfileAvatar(from: siteURL) {
            log("Icon", "Found profile avatar for \(domain)")
            return cache(image, cacheKey: cacheKey, filePath: filePath)
        }

        let iconDomain = FeedIconAlternateDomains.iconDomain(for: domain)
        if iconDomain != domain {
            log("Icon", "Mapped domain \(domain) → \(iconDomain)")
        }

        guard let url = URL(string: "https://\(iconDomain)") else {
            log("Icon", "Invalid domain URL: \(domain)")
            recordFailedLookup(cacheKey)
            return nil
        }

        let homepage = await fetchHomepage(url)

        if let homepage, let image = await fetchAppleTouchIcon(html: homepage.html, baseURL: homepage.baseURL) {
            log("Icon", "Found HTML apple-touch-icon for \(domain)")
            return cache(image, cacheKey: cacheKey, filePath: filePath)
        }

        if let touchURL = URL(string: "https://\(iconDomain)/apple-touch-icon.png"),
           let (data, _) = try? await Self.urlSession.data(from: touchURL),
           let image = PlatformImage(data: data) {
            log("Icon", "Direct apple-touch-icon for \(domain)")
            return cache(image, cacheKey: cacheKey, filePath: filePath)
        }

        if let homepage, let image = await fetchManifestIcon(html: homepage.html, baseURL: homepage.baseURL) {
            log("Icon", "Found manifest icon for \(domain)")
            return cache(image, cacheKey: cacheKey, filePath: filePath)
        }

        do {
            let configuration = FaviconFinder.Configuration(
                prefetchedHTML: homepage.flatMap { try? SwiftSoup.parse($0.html, $0.baseURL.absoluteString) }
            )
            let iconURLs = try await FaviconFinder(url: url, configuration: configuration).fetchFaviconURLs()
            guard let bestIconURL = iconURLs.first else {
                log("Icon", "No icon URLs found for \(domain)")
                recordFailedLookup(cacheKey)
                return nil
            }
            log("Icon", "Downloading icon from \(bestIconURL) for \(domain)")
            let icon = try await bestIconURL.download()
            guard let iconImage = icon.image else {
                log("Icon", "Failed to decode icon image for \(domain)")
                recordFailedLookup(cacheKey)
                return nil
            }
            return cache(iconImage.image, cacheKey: cacheKey, filePath: filePath)
        } catch {
            log("Icon", "FaviconFinder failed for \(domain): \(error.localizedDescription)")
            recordFailedLookup(cacheKey)
            return nil
        }
    }
}
