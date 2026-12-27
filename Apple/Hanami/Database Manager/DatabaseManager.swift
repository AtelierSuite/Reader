import Foundation
@preconcurrency import SQLite

public nonisolated final class DatabaseManager: @unchecked Sendable {

    public static let shared = DatabaseManager()

    @concurrent public static func retryRead<Value: Sendable>(
        _ read: @escaping @Sendable () throws -> Value
    ) async -> Value? {
        for delay in [0, 150, 300, 1000, 3000, 6000] {
            if delay > 0 { try? await Task.sleep(for: .milliseconds(delay)) }
            guard !Task.isCancelled else { return nil }
            do {
                let result = try read()
                return Task.isCancelled ? nil : result
            } catch is CancellationError {
                return nil
            } catch {
                log("DatabaseManager", "Read failed: \(error)")
            }
        }
        return nil
    }

    public static let databasePath: String = {
        AppGroup.storageURL.appendingPathComponent("Sakura.feeds").path
    }()

    private let connectionLock = NSLock()
    private var primaryConnection: Connection
    private var readOnlyConnection: Connection
    private var cachedImageConnection: Connection?

    public var database: Connection {
        connectionLock.withLock { primaryConnection }
    }

    /// Main-thread reads use their own connection so they don't queue behind
    /// refresh transactions on `database`; WAL lets it read during a write.
    public var readDatabase: Connection {
        connectionLock.withLock { readOnlyConnection }
    }

    var imageDatabase: Connection {
        connectionLock.withLock {
            if let existing = cachedImageConnection {
                return existing
            }
            if let created = Self.makeImageCacheConnection() {
                cachedImageConnection = created
                return created
            }
            return primaryConnection
        }
    }

    #if DEBUG
    init(testDatabaseURL: URL) throws {
        primaryConnection = try Connection(testDatabaseURL.path)
        readOnlyConnection = primaryConnection
        try createTables()
    }
    #endif

    private init() {
        do {
            let databaseExisted = FileManager.default.fileExists(atPath: Self.databasePath)
            let primary = try Connection(Self.databasePath)
            try Self.applyConnectionPragmas(primary)
            let reader = try Self.makeReadConnection()
            primaryConnection = primary
            readOnlyConnection = reader
            if !Self.isRunningInAppExtension || !databaseExisted {
                try createTables()
            }
            #if !(DEBUG && ATELIER_SCREENSHOTS && (targetEnvironment(simulator) || os(macOS)))
            if !Self.isRunningInAppExtension {
                runVersionedMigrations()
                scheduleBackgroundMaintenance()
            }
            #endif
        } catch {
            fatalError("Database initialization failed: \(error)")
        }
    }

    private func runVersionedMigrations() {
        fixupIfVersionChanged()
        wipeSummaryHeadlinesIfPromptVersionChanged()
        invalidateStaleParserCache()
        migrateContentInsightsToggle()
        invalidateStaleSimilarContentCache()
    }

    static let isRunningInAppExtension: Bool = Bundle.main.bundleURL.pathExtension == "appex"

    private static let versionGateKeys = [
        "App.DatabaseVersion",
        "App.ParserVersion.HTMLContentExtractor",
        "Intelligence.SimilarContent.AlgorithmVersion",
        "SummaryHeadlines.PromptVersion"
    ]

    /// Version gates must read the same values in every process, and
    /// `UserDefaults.standard` is per-process for extensions. Existing values are
    /// seeded from `.standard` so upgrading users don't re-run the migrations.
    nonisolated(unsafe) static let versionGateDefaults: UserDefaults = {
        guard let sharedDefaults = UserDefaults(suiteName: AppGroup.identifier) else {
            return .standard
        }
        for key in versionGateKeys where sharedDefaults.object(forKey: key) == nil {
            if let existing = UserDefaults.standard.object(forKey: key) {
                sharedDefaults.set(existing, forKey: key)
            }
        }
        return sharedDefaults
    }()

    /// Replaces the current database connection and re-creates tables.
    public func reconnect() throws {
        let primary = try Connection(Self.databasePath)
        try Self.applyConnectionPragmas(primary)
        let reader = try Self.makeReadConnection()
        connectionLock.withLock {
            primaryConnection = primary
            readOnlyConnection = reader
            cachedImageConnection = nil
        }
        try createTables()
    }

    private static func makeReadConnection() throws -> Connection {
        let connection = try Connection(databasePath)
        connection.busyTimeout = 5.0
        try connection.run("PRAGMA query_only = 1")
        DatabaseSuspensionGate.shared.register(connection)
        return connection
    }

    private static func makeImageCacheConnection() -> Connection? {
        guard let connection = try? Connection(databasePath) else { return nil }
        connection.busyTimeout = 5.0
        _ = try? connection.run("PRAGMA journal_mode = WAL")
        _ = try? connection.run("PRAGMA synchronous = NORMAL")
        applyDataProtection(atPath: databasePath)
        DatabaseSuspensionGate.shared.register(connection)
        return connection
    }

    /// Enables WAL mode and raises busy timeout so reads don't stall behind writes.
    private static func applyConnectionPragmas(_ connection: Connection) throws {
        connection.busyTimeout = 5.0
        try connection.run("PRAGMA journal_mode = WAL")
        try connection.run("PRAGMA synchronous = NORMAL")
        applyDataProtection(atPath: databasePath)
        DatabaseSuspensionGate.shared.register(connection)
    }

    /// Lowers the database file's data protection so a SQLite lock held while the
    /// device is locked in the background doesn't trigger a `0xdead10cc` watchdog
    /// kill. The WAL/SHM siblings must match the main file's protection class.
    static func applyDataProtection(atPath path: String) {
        let fileManager = FileManager.default
        let attributes: [FileAttributeKey: Any] = [
            .protectionKey: FileProtectionType.completeUntilFirstUserAuthentication
        ]
        for suffix in ["", "-wal", "-shm"] {
            let filePath = path + suffix
            guard fileManager.fileExists(atPath: filePath) else { continue }
            try? fileManager.setAttributes(attributes, ofItemAtPath: filePath)
        }
    }

    private func invalidateStaleParserCache() {
        let key = "App.ParserVersion.HTMLContentExtractor"
        let defaults = Self.versionGateDefaults
        let stored = defaults.integer(forKey: key)
        if stored < ContentResolver.parserVersion {
            do {
                try invalidateAllCachedArticleContent()
                defaults.set(ContentResolver.parserVersion, forKey: key)
            } catch {
                log("DatabaseManager", "Cannot invalidate parser cache: \(error)")
            }
        }
    }

    /// Collapses legacy intelligence toggles into `Intelligence.ContentInsights.Enabled`.
    private func migrateContentInsightsToggle() {
        let defaults = UserDefaults.standard
        let migratedKey = "Intelligence.ContentInsights.Migrated"
        guard !defaults.bool(forKey: migratedKey) else { return }
        let legacySimilar = defaults.bool(forKey: "Intelligence.SimilarContent.Enabled")
        let legacyTopics = defaults.bool(forKey: "Intelligence.TopicsPeople.Enabled")
        if legacySimilar || legacyTopics {
            defaults.set(true, forKey: "Intelligence.ContentInsights.Enabled")
        }
        defaults.removeObject(forKey: "Intelligence.SimilarContent.Enabled")
        defaults.removeObject(forKey: "Intelligence.TopicsPeople.Enabled")
        defaults.set(true, forKey: migratedKey)
    }

    /// Bumps the similar-content algorithm version and wipes the cache on upgrade.
    private func invalidateStaleSimilarContentCache() {
        let key = "Intelligence.SimilarContent.AlgorithmVersion"
        let current = 2   // v1: embedding-only; v2: hybrid embedding + entity Jaccard
        let defaults = Self.versionGateDefaults
        let stored = defaults.integer(forKey: key)
        guard stored < current else { return }
        Task.detached(priority: .utility) { [weak self] in
            guard let databaseManager = self else { return }
            await withBackgroundActivity(reason: "similar-content-cache-invalidation") {
                guard !Task.isCancelled else { return }
                do {
                    try databaseManager.invalidateSimilarContentCache()
                    DatabaseManager.versionGateDefaults.set(current, forKey: key)
                } catch {
                    log("DatabaseManager", "Cannot invalidate similar content cache: \(error)")
                }
            }
        }
    }

    private func fixupIfVersionChanged() {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        let current = "\(version).\(build)"
        let defaults = Self.versionGateDefaults
        let stored = defaults.string(forKey: "App.DatabaseVersion")
        if current != stored, fixup() {
            defaults.set(current, forKey: "App.DatabaseVersion")
        }
    }
}
