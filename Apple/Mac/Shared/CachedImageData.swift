import AppKit
import Hanami

/// Reads an image from the database's image cache, as iOS does, before going to the network,
/// and keeps what it downloads there so it isn't fetched again after a restart.
enum CachedImageData {

    // NSCache is thread-safe.
    nonisolated(unsafe) private static let decodedImages: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.totalCostLimit = 150 * 1024 * 1024
        return cache
    }()

    @concurrent nonisolated static func load(_ url: URL) async -> Data? {
        if let cached = try? DatabaseManager.shared.cachedImageData(for: url.absoluteString) {
            return cached
        }
        guard let (data, response) = try? await URLSession.shared.data(for: .sakuraImage(url: url)) else {
            return nil
        }
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 200
        if (200..<300).contains(statusCode), !data.isEmpty {
            try? DatabaseManager.shared.cacheImageData(ImageDownsampler.cacheableData(data), for: url.absoluteString)
        }
        return data
    }

    nonisolated static func cachedImage(_ url: URL, maxPixelSize: CGFloat) -> NSImage? {
        decodedImages.object(forKey: cacheKey(url, maxPixelSize))
    }

    /// Decodes off the main thread at no more than `maxPixelSize`; `NSImage(data:)`
    /// defers decoding to the first draw, which stalls scrolling on large images.
    @concurrent nonisolated static func image(_ url: URL, maxPixelSize: CGFloat) async -> NSImage? {
        if let cached = cachedImage(url, maxPixelSize: maxPixelSize) {
            return cached
        }
        guard let data = await load(url),
              let image = ImageDownsampler.downsample(data, maxPixelSize: maxPixelSize) else {
            return nil
        }
        let rawCost = image.size.width * image.size.height * 4
        let cost = rawCost.isFinite && rawCost >= 0
            ? Int(min(rawCost, Double(Int.max / 2)))
            : 0
        decodedImages.setObject(image, forKey: cacheKey(url, maxPixelSize), cost: cost)
        return image
    }

    nonisolated private static func cacheKey(_ url: URL, _ maxPixelSize: CGFloat) -> NSString {
        let pixelSize = maxPixelSize.isFinite ? Int(min(max(maxPixelSize, 0), Double(Int.max / 2))) : 0
        return "\(url.absoluteString)|\(pixelSize)" as NSString
    }
}
