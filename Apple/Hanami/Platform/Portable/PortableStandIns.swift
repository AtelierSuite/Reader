#if !canImport(Darwin)
import Foundation
import Synchronization

// Stand-ins for Apple-only services, so the rest of Hanami builds unchanged on other platforms.

public nonisolated final class PlatformImage: @unchecked Sendable {
    public let data: Data

    public init?(data: Data) {
        guard !data.isEmpty else { return nil }
        self.data = data
    }

    public func pngData() -> Data? { data }

    public func centerSquareCropped() -> PlatformImage { self }
}

public nonisolated final class CloudSyncEngine: @unchecked Sendable {
    public static let shared = CloudSyncEngine()
    static let itemStatusIDPrefix = "status."

    public var onRemoteChangesApplied: (@Sendable (Bool) -> Void)?
    public var onRemoteFeedDeleted: (@Sendable (Feed) -> Void)?

    public func startIfEnabled() {}
    public func noteFeedChanged(syncID: String?) {}
    public func noteFeedDeleted(syncID: String?) {}
    public func noteListChanged(syncID: String?) {}
    public func noteListDeleted(syncID: String?) {}
    public func noteItemStatusChanged() {}
    public func noteItemStatusesDeleted(syncIDs: [String]) {}
    public func notePagePreferenceChanged() {}
}

public final class Iconography {
    public static let shared = Iconography()

    public nonisolated static let urlSession: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 15
        return URLSession(configuration: configuration)
    }()

    public func hasProfilePhoto(for feed: Feed) -> Bool { false }
    public func refetchProfilePhoto(for feed: Feed) async -> Bool { false }
    public func refreshAllIcons(for feeds: [Feed]) async {}
    public func setCustomIcon(_ image: PlatformImage, feedID: Int64) {}
    public func icon(for domain: String, siteURL: String? = nil) async -> PlatformImage? { nil }
}

public nonisolated enum InitialsAvatar {
    static func renderToImage(name: String, size: CGFloat = 128) -> PlatformImage? { nil }
}

public nonisolated enum ImageDownsampler {
    static func cacheableData(_ data: Data, maxPixelSize: CGFloat = 0) -> Data { data }
}

public nonisolated enum SpotlightIndexer {
    public static let schemaVersion: Int = 1
    public static let schemaVersionDefaultsKey = "App.SpotlightIndexVersion"
    public static func indexArticles(_ articles: [Article], feedTitle: String?) {}
    public static func reindexAllArticles(in feeds: [Feed], database: DatabaseManager) {}
    public static func removeArticles(feedID: Int64, articleIDs: [Int64]) {}
    public static func removeAllArticles() {}
}

public final class WebViewExtractor {
    public nonisolated struct Extraction: Sendable {
        public var text: String?
        public var pageTitle: String?
        public var challenged: Bool
        public var paywalled: Bool = false
    }

    public nonisolated static func requiresWebView(for url: URL) -> Bool { false }

    public nonisolated static func extractText(from url: URL, excludeTitle: String? = nil) async -> String? { nil }

    public nonisolated static func extract(from url: URL, excludeTitle: String? = nil) async -> Extraction {
        Extraction(text: nil, pageTitle: nil, challenged: false)
    }
}

public final class NewContentNotifier {
    public static let shared = NewContentNotifier()
    public func postNotificationsForNewContent() async {}
    public func removeDeliveredNotificationsForReadContent() async {}
    public func removeDeliveredNotifications(forFeedID feedID: Int64) async {}
}

public nonisolated enum NewContentNotifications {
    public static let enabledKey = "Notifications.Enabled"
    public static func startTrackingIfNeeded(database: DatabaseManager = .shared) {}
    public static func postDidChange() {}
}

public nonisolated enum NetworkMonitor {
    public static func currentPathIsExpensive(timeout: TimeInterval = 1.0) async -> Bool? { nil }
}

public nonisolated enum NLPProcessingCoordinator {
    public static func processNewArticlesIfEnabled(
        onBegin: @escaping @Sendable (Int) async -> Void = { _ in },
        onProgress: @escaping @Sendable (Int) async -> Void = { _ in }
    ) async {}
    public static func processArticles(ids: [Int64]) async {}
}

public nonisolated enum HeadlineSummarizer {
    public static let promptVersion = 4
}

public enum AdultSite: Sendable {
    case dlsite
    case fanza
}

public enum AdultContentGate {
    public nonisolated static func cookie(for site: AdultSite) -> HTTPCookie {
        let (name, domain): (String, String) = switch site {
        case .dlsite: ("adultchecked", ".dlsite.com")
        case .fanza: ("age_check_done", ".dmm.co.jp")
        }
        return HTTPCookie(properties: [.domain: domain, .path: "/", .name: name, .value: "1"])!
    }
}

nonisolated struct SpeechTranscriptionEngine: Sendable {
    static let isSupportedOnDevice = false

    func transcribe(
        audioFileURL: URL, locale: Locale, progress: (@Sendable (Double) -> Void)?
    ) async throws -> [TranscriptSegment] {
        throw TranscriptionError.notAvailable
    }

    func supportedLocale(for locale: Locale) async -> Locale? { nil }

    func installModel(for locale: Locale, progress: (@Sendable (Double) -> Void)?) async throws {}

    func releaseModels() async {}
}

nonisolated enum TranscriptLanguage {
    static func locale(for sample: String) -> Locale { .current }
}

public enum RedditWebFeedError: Error {
    case loadFailed
    case timedOut
    case challenge
    case noPosts
}

public final class RedditWebFeedScraper {
    public init() {}

    public static func communityIcon(subreddit: String) async -> String? { nil }

    public func fetch(from pageURL: URL, existingPostIDs: Set<String>, limit: Int = 50) async throws -> [RedditWebPost] {
        throw RedditWebFeedError.loadFailed
    }

    public func fetchPost(from url: URL) async throws -> RedditPostFetchResult {
        throw RedditWebFeedError.loadFailed
    }
}

public nonisolated final class OSAllocatedUnfairLock<State>: @unchecked Sendable {
    private let lock = NSLock()
    private var state: State

    public init(initialState: State) {
        state = initialState
    }

    public func withLock<Result>(_ body: (inout State) throws -> Result) rethrows -> Result {
        lock.lock()
        defer { lock.unlock() }
        return try body(&state)
    }
}
#endif

#if !canImport(Darwin)
nonisolated extension String.Encoding {
    init?(ianaCharsetName name: String) {
        switch name.lowercased() {
        case "utf-8", "utf8": self = .utf8
        case "utf-16", "utf16": self = .utf16
        case "utf-16le": self = .utf16LittleEndian
        case "utf-16be": self = .utf16BigEndian
        case "us-ascii", "ascii": self = .ascii
        case "iso-8859-1", "latin1", "iso8859-1": self = .isoLatin1
        case "iso-8859-2", "latin2": self = .isoLatin2
        case "windows-1250", "cp1250": self = .windowsCP1250
        case "windows-1251", "cp1251": self = .windowsCP1251
        case "windows-1252", "cp1252": self = .windowsCP1252
        case "windows-1253", "cp1253": self = .windowsCP1253
        case "windows-1254", "cp1254": self = .windowsCP1254
        case "shift_jis", "shift-jis", "sjis", "x-sjis", "windows-31j", "cp932", "ms932": self = .shiftJIS
        case "euc-jp", "x-euc-jp": self = .japaneseEUC
        case "iso-2022-jp": self = .iso2022JP
        default: return nil
        }
    }
}
#endif

#if !canImport(Darwin)
public nonisolated extension FileManager {
    func containerURL(forSecurityApplicationGroupIdentifier groupIdentifier: String) -> URL? { nil }
}

public nonisolated extension NSData {
    enum CompressionAlgorithm {
        case lzfse, lz4, lzma, zlib
    }

    func decompressed(using algorithm: CompressionAlgorithm) throws -> NSData {
        throw CocoaError(.featureUnsupported)
    }
}

/// Strings Hanami looks up with `String(localized:table:)`, keyed `<table>:<key>` as the Windows
/// app's string tables are. The host fills it in at start.
public nonisolated enum PortableLocalization {
    nonisolated(unsafe) public static var strings: [String: String] = [:]
}

public nonisolated extension String {
    typealias LocalizationValue = String

    init(
        localized key: String, defaultValue: String? = nil, table: String? = nil, bundle: Bundle? = nil,
        locale: Locale = .current, comment: StaticString? = nil
    ) {
        let lookup = table.map { "\($0):\(key)" } ?? key
        self = PortableLocalization.strings[lookup] ?? PortableLocalization.strings[key] ?? defaultValue ?? key
    }
}
#endif
