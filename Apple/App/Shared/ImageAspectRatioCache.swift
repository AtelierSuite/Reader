import UIKit

nonisolated final class ImageAspectRatioCache: @unchecked Sendable {

    static let shared = ImageAspectRatioCache()
    private let cache = NSCache<NSString, NSNumber>()
    private let lock = NSLock()
    private var feedOrientationCounts: [Int64: (portrait: Int, total: Int)] = [:]

    static let portraitAspectThreshold: CGFloat = 0.78

    private init() {
        cache.countLimit = 4096
    }

    func aspectRatio(for urlString: String) -> CGFloat? {
        guard let ratio = cache.object(forKey: urlString as NSString) else { return nil }
        return CGFloat(ratio.doubleValue)
    }

    func isPortrait(urlString: String?) -> Bool {
        guard let urlString, let ratio = aspectRatio(for: urlString) else { return false }
        return ratio > 0 && ratio <= Self.portraitAspectThreshold
    }

    func recordAspectRatio(of image: UIImage, for urlString: String) {
        guard image.size.width > 0, image.size.height > 0 else { return }
        let ratio = Double(image.size.width / image.size.height)
        cache.setObject(NSNumber(value: ratio), forKey: urlString as NSString)
    }

    func recordFeedImage(urlString: String, feedID: Int64) {
        guard let ratio = aspectRatio(for: urlString), ratio > 0 else { return }
        let isPortraitImage = ratio <= Self.portraitAspectThreshold
        lock.withLock {
            var counts = feedOrientationCounts[feedID, default: (0, 0)]
            counts.total += 1
            if isPortraitImage { counts.portrait += 1 }
            feedOrientationCounts[feedID] = counts
        }
    }

    func isConsistentlyPortrait(feedID: Int64) -> Bool {
        lock.withLock {
            guard let counts = feedOrientationCounts[feedID], counts.total >= 2 else { return false }
            return Double(counts.portrait) / Double(counts.total) >= 0.8
        }
    }
}
