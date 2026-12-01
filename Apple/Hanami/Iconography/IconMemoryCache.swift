import Foundation

/// A bounded stand-in for a dictionary of icons, which the system can also empty under memory pressure.
public nonisolated final class IconMemoryCache: @unchecked Sendable {

    private let cache: NSCache<NSString, PlatformImage> = {
        let cache = NSCache<NSString, PlatformImage>()
        cache.countLimit = 400
        return cache
    }()

    public subscript(key: String) -> PlatformImage? {
        get { cache.object(forKey: key as NSString) }
        set {
            if let newValue {
                cache.setObject(newValue, forKey: key as NSString)
            } else {
                cache.removeObject(forKey: key as NSString)
            }
        }
    }

    public func removeAll() {
        cache.removeAllObjects()
    }
}
