#if !canImport(Darwin)
import Foundation

/// Foundation keeps UserDefaults only in memory on Windows, so the app's settings are saved to a
/// property list beside the database and restored at launch.
public enum PortableDefaults {

    private static var fileURL: URL {
        AppGroup.storageURL.appendingPathComponent("Preferences.plist")
    }

    private static var saved: NSDictionary = [:]
    private static var lastCheck = Date.distantPast

    public static func load() {
        if let data = try? Data(contentsOf: fileURL),
           let values = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
            for (key, value) in values {
                UserDefaults.standard.set(value, forKey: key)
            }
        }
        saved = NSDictionary(dictionary: persistable())
    }

    /// Called often by the host; writes the file when anything has changed, at most every couple of seconds.
    public static func saveIfChanged() {
        guard Date().timeIntervalSince(lastCheck) > 2 else { return }
        lastCheck = Date()
        let values = NSDictionary(dictionary: persistable())
        guard !values.isEqual(saved) else { return }
        do {
            let data = try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
            try data.write(to: fileURL, options: .atomic)
            saved = values
        } catch {
            log("Defaults", "Couldn't save preferences: \(error)")
        }
    }

    private static func persistable() -> [String: Any] {
        UserDefaults.standard.dictionaryRepresentation().filter { key, value in
            !["NS", "Apple", "AK", "com.apple."].contains { key.hasPrefix($0) }
                && PropertyListSerialization.propertyList(value, isValidFor: .binary)
        }
    }
}
#endif
