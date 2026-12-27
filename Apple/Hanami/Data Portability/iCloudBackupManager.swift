import Foundation
@preconcurrency import SQLite
#if canImport(UIKit)
import UIKit
#endif

public nonisolated final class iCloudBackupManager: @unchecked Sendable {

    public static let shared = iCloudBackupManager()

    // MARK: - Backup Interval

    public enum BackupInterval: Int, CaseIterable, Identifiable {
        case everyNight = 86400
        case every12Hours = 43200
        case every6Hours = 21600
        case off = 0

        public static func configured(in defaults: UserDefaults = .standard) -> Self {
            guard let value = defaults.object(forKey: "iCloudBackup.Interval") as? Int else { return .everyNight }
            return Self(rawValue: value) ?? .everyNight
        }

        public var id: Int { rawValue }
    }

    // MARK: - Metadata

    public struct BackupMetadata: Codable, Sendable {
        public let date: Date
        public let appVersion: String
        public let deviceName: String
        public let feedCount: Int
        public let articleCount: Int
    }

    // MARK: - iCloud Availability

    public func isICloudAvailable() -> Bool {
        FileManager.default.ubiquityIdentityToken != nil
    }

    // MARK: - Backup

    @concurrent
    public func backupNow() async throws {
        guard isICloudAvailable(),
              let containerURL = iCloudContainerURL() else {
            throw BackupError.iCloudUnavailable
        }

        try await withBackgroundActivity(reason: "icloud-backup") {
            try Task.checkCancellation()
            let documentsURL = containerURL.appendingPathComponent("Documents")
            try FileManager.default.createDirectory(at: documentsURL,
                                                     withIntermediateDirectories: true)

            let cleanedURL = try self.createCleanedBackup()
            defer { try? FileManager.default.removeItem(at: cleanedURL) }
            try Task.checkCancellation()

            let destinationURL = documentsURL.appendingPathComponent("Sakura.feeds")
            let stagingURL = documentsURL.appendingPathComponent("Sakura-\(UUID().uuidString).feeds.tmp")
            defer { try? FileManager.default.removeItem(at: stagingURL) }
            try FileManager.default.copyItem(at: cleanedURL, to: stagingURL)
            if FileManager.default.fileExists(atPath: destinationURL.path) {
                _ = try FileManager.default.replaceItemAt(destinationURL, withItemAt: stagingURL)
            } else {
                try FileManager.default.moveItem(at: stagingURL, to: destinationURL)
            }

            let metadata = try self.buildMetadata()
            let metadataURL = documentsURL.appendingPathComponent("backup-metadata.json")
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(metadata)
            try data.write(to: metadataURL, options: .atomic)

            UserDefaults.standard.set(Date().timeIntervalSince1970,
                                      forKey: "iCloudBackup.LastBackupDate")
        }
    }

    /// Runs a backup if the user's chosen interval has elapsed (allows 10% slack for timing drift).
    @concurrent
    public func backupIfScheduled() async {
        let interval = iCloudBackupManager.BackupInterval.configured()
        guard interval != .off else { return }
        guard isICloudAvailable() else { return }

        let lastBackup = UserDefaults.standard.double(forKey: "iCloudBackup.LastBackupDate")
        let elapsed = Date().timeIntervalSince1970 - lastBackup
        let threshold = Double(interval.rawValue) * 0.9
        guard elapsed >= threshold else { return }

        try? await backupNow()
    }

    // MARK: - Restore

    @concurrent
    public func backupMetadata() async -> BackupMetadata? {
        guard let containerURL = iCloudContainerURL() else { return nil }
        let metadataURL = containerURL
            .appendingPathComponent("Documents")
            .appendingPathComponent("backup-metadata.json")

        if !FileManager.default.fileExists(atPath: metadataURL.path) {
            try? FileManager.default.startDownloadingUbiquitousItem(at: metadataURL)
            for _ in 0..<20 {
                try? await Task.sleep(nanoseconds: 250_000_000)
                if FileManager.default.fileExists(atPath: metadataURL.path) { break }
            }
        }

        guard let data = try? Data(contentsOf: metadataURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(BackupMetadata.self, from: data)
    }

    @concurrent
    public func restore() async throws {
        guard let containerURL = iCloudContainerURL() else {
            throw BackupError.iCloudUnavailable
        }

        let backupURL = containerURL
            .appendingPathComponent("Documents")
            .appendingPathComponent("Sakura.feeds")

        if !FileManager.default.fileExists(atPath: backupURL.path) {
            try FileManager.default.startDownloadingUbiquitousItem(at: backupURL)
            for _ in 0..<60 {
                try await Task.sleep(nanoseconds: 500_000_000)
                if FileManager.default.fileExists(atPath: backupURL.path) { break }
            }
        }

        guard FileManager.default.fileExists(atPath: backupURL.path) else {
            throw BackupError.backupNotFound
        }

        try await withBackgroundActivity(reason: "icloud-restore") {
            let backupConnection = try Connection(backupURL.path, readonly: true)
            backupConnection.busyTimeout = 5.0
            DatabaseSuspensionGate.shared.register(backupConnection)
            let restoredRecipes = try PetalBackupArchive.read(from: backupConnection)
            let restoredCustomIcons = try CustomIconBackupArchive.read(from: backupConnection)
            for entry in restoredRecipes {
                try PetalStore.shared.save(entry.recipe)
                if let iconData = entry.iconData {
                    try PetalStore.shared.saveIcon(iconData, for: entry.recipe.id)
                }
            }
            let hasWebFeeds = (try backupConnection.scalar(
                "SELECT count(*) FROM feeds WHERE url LIKE 'petal://%'"
            ) as? Int64 ?? 0) > 0

            let dbPath = DatabaseManager.databasePath
            let dbURL = URL(fileURLWithPath: dbPath)

            let stagedURL = dbURL.deletingLastPathComponent()
                .appendingPathComponent("Restore-\(UUID().uuidString).feeds")
            defer { try? FileManager.default.removeItem(at: stagedURL) }
            try FileManager.default.copyItem(at: backupURL, to: stagedURL)

            for suffix in ["", "-wal", "-shm"] {
                let fileURL = URL(fileURLWithPath: dbPath + suffix)
                if FileManager.default.fileExists(atPath: fileURL.path) {
                    try FileManager.default.removeItem(at: fileURL)
                }
            }

            try FileManager.default.moveItem(at: stagedURL, to: dbURL)
            try DatabaseManager.shared.reconnect()
            await Iconography.shared.replaceCache(withRestoredCustomIcons: restoredCustomIcons)
            if hasWebFeeds {
                UserDefaults.standard.set(true, forKey: "Labs.PetalRecipes")
            }
            // The restored database carries another device's sync bookkeeping;
            // start over so the engine reconciles against CloudKit from scratch.
            CloudSyncEngine.shared.resetAfterRestore()
        }
    }

    // MARK: - Last Backup Date

    public var lastBackupDate: Date? {
        let timestamp = UserDefaults.standard.double(forKey: "iCloudBackup.LastBackupDate")
        guard timestamp > 0 else { return nil }
        return Date(timeIntervalSince1970: timestamp)
    }
    private func iCloudContainerURL() -> URL? {
        FileManager.default.url(forUbiquityContainerIdentifier: "iCloud.com.tsubuzaki.SakuraRSS")
    }

    private func createCleanedBackup() throws -> URL {
        let tempDB = FileManager.default.temporaryDirectory
            .appendingPathComponent("Sakura-backup-\(UUID().uuidString).feeds")
        let sourceConnection = try Connection(DatabaseManager.databasePath, readonly: true)
        sourceConnection.busyTimeout = 5.0
        DatabaseSuspensionGate.shared.register(sourceConnection)
        let connection = try Connection(tempDB.path)
        connection.busyTimeout = 5.0
        let backup = try sourceConnection.backup(usingConnection: connection)
        repeat {
            try Task.checkCancellation()
            try backup.step(pagesToCopy: .limited(number: 200))
        } while backup.remainingPages > 0

        try Task.checkCancellation()
        try connection.run("DELETE FROM image_cache")
        try connection.run("DELETE FROM summary_cache")
        let entries = PetalStore.shared.allRecipes().map { recipe in
            PetalBackupArchive.Entry(
                recipe: recipe,
                iconData: PetalStore.shared.iconData(for: recipe.id)
            )
        }
        try PetalBackupArchive.write(entries, to: connection)
        let customIconFeedIDs = try connection.rows(
            "SELECT id FROM feeds WHERE custom_icon_url IS NOT NULL AND custom_icon_url != 'none'"
        ).compactMap { $0[0] as? Int64 }
        try CustomIconBackupArchive.write(
            Iconography.shared.customIconData(feedIDs: customIconFeedIDs), to: connection
        )
        try Task.checkCancellation()
        try connection.run("VACUUM")

        try connection.run("PRAGMA wal_checkpoint(TRUNCATE)")
        try connection.run("PRAGMA journal_mode = DELETE")

        return tempDB
    }

    private func buildMetadata() throws -> BackupMetadata {
        let database = DatabaseManager.shared
        let feedCount = try database.totalFeedCount()
        let articleCount = try database.database.scalar(database.articles.count)
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        #if canImport(UIKit)
        let deviceName = UIDevice.current.name
        #else
        let deviceName = Host.current().localizedName ?? "Mac"
        #endif
        return BackupMetadata(
            date: Date(),
            appVersion: version,
            deviceName: deviceName,
            feedCount: feedCount,
            articleCount: articleCount
        )
    }

    // MARK: - Errors

    public enum BackupError: LocalizedError {
        case iCloudUnavailable
        case backupNotFound

        public var errorDescription: String? {
            switch self {
            case .iCloudUnavailable: String(localized: "iCloudBackup.Unavailable", table: "DataManagement")
            case .backupNotFound: String(localized: "iCloudBackup.RestoreError", table: "DataManagement")
            }
        }
    }
}
