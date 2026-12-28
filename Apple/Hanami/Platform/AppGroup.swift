import Foundation

public enum AppGroup {

    #if DEBUG && ATELIER_SCREENSHOTS && (targetEnvironment(simulator) || os(macOS))
    public nonisolated static let identifier = "com.tsubuzaki.AtelierScreenshots.Reader"
    public nonisolated static var containerURL: URL? { storageURL }
    public nonisolated static var sharedDefaults: UserDefaults? { .standard }

    public nonisolated static let sampleFolder: URL = {
        guard Bundle.main.object(forInfoDictionaryKey: "AtelierScreenshotBuild") as? Bool == true,
              let token = UserDefaults.standard.string(forKey: "ScreenshotRun"),
              let run = UUID(uuidString: token) else { fatalError("Use the isolated screenshot runner") }
        #if os(macOS)
        guard let language = UserDefaults.standard.string(forKey: "ScreenshotLanguage"),
              ["en", "ja"].contains(language) else { fatalError("Unknown screenshot language") }
        return URL.downloadsDirectory.appending(path: run.uuidString).appending(path: language)
        #else
        return URL.cachesDirectory.appending(path: run.uuidString)
        #endif
    }()

    public nonisolated static let storageURL: URL = {
        let path = sampleFolder
        guard FileManager.default.fileExists(atPath: path.appendingPathComponent("ids.tsv").path),
              FileManager.default.fileExists(atPath: path.appendingPathComponent("Sakura.feeds").path) else {
            fatalError("Run Seed/seed.py before launching")
        }
        return path
    }()
    #else
    /// The iOS-style identifier on macOS too, so the native app opens the same
    /// group container the Catalyst build has been writing to.
    public nonisolated static let identifier = "group.com.tsubuzaki.SakuraRSS"

    public nonisolated static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
    }

    public nonisolated static var sharedDefaults: UserDefaults? {
        UserDefaults(suiteName: identifier)
    }

    /// Where shared storage lives. Unprovisioned local macOS builds are handed
    /// a group container path that either does not exist or, once another app
    /// owns it, is blocked by container protection, so the directory is
    /// confirmed readable before it is trusted.
    public nonisolated static var storageURL: URL {
        if let containerURL,
           (try? FileManager.default.contentsOfDirectory(atPath: containerURL.path)) != nil {
            return containerURL
        }
        let fallback = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SakuraRSS", isDirectory: true)
        try? FileManager.default.createDirectory(at: fallback, withIntermediateDirectories: true)
        return fallback
    }
    #endif
}
