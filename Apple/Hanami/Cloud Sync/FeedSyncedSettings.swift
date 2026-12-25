import Foundation

/// Per-feed settings that travel with the Feed record. Display style, open
/// mode, content source and the pre-release toggle live in UserDefaults
/// under the local feed ID, so they are read and written here by key.
public nonisolated struct FeedSyncedSettings: Sendable, Equatable {

    static let ruleTypes = ["allowed_keyword", "muted_keyword", "muted_author"]

    var rules: [String: [String]] = [:]
    var displayStyle: String?
    var openMode: String?
    var articleSource: String?
    var hidesPrereleases = false
    var hidesWatched = false
    var contentOverride: ContentOverride?

    var hasCustomization: Bool {
        rules.values.contains { !$0.isEmpty } || displayStyle != nil || openMode != nil
            || articleSource != nil || hidesPrereleases || hidesWatched || contentOverride != nil
    }

    public static func displayStyleKey(feedID: Int64) -> String { "Display.Style.\(feedID)" }
    public static func openModeKey(feedID: Int64) -> String { "openMode-\(feedID)" }
    public static func articleSourceKey(feedID: Int64) -> String { "articleSource-\(feedID)" }

    static func load(feedID: Int64, database: DatabaseManager) throws -> FeedSyncedSettings {
        let defaults = UserDefaults.standard
        let storedRules = try database.allRules(forFeedID: feedID, forWrite: true)
        return FeedSyncedSettings(
            rules: storedRules.filter { ruleTypes.contains($0.key) },
            displayStyle: defaults.string(forKey: displayStyleKey(feedID: feedID)),
            openMode: defaults.string(forKey: openModeKey(feedID: feedID)),
            articleSource: defaults.string(forKey: articleSourceKey(feedID: feedID)),
            hidesPrereleases: defaults.bool(forKey: GitHubReleases.hidesPrereleasesKey(forFeedID: feedID)),
            hidesWatched: defaults.bool(forKey: LetterboxdDialect.hidesWatchedKey(forFeedID: feedID)),
            contentOverride: try database.contentOverride(forFeedID: feedID, forSync: true)
        )
    }

    func apply(toFeedID feedID: Int64, database: DatabaseManager) throws {
        for ruleType in Self.ruleTypes {
            try database.replaceRules(feedID: feedID, type: ruleType, values: rules[ruleType] ?? [])
        }
        if let contentOverride {
            try database.upsertContentOverride(ContentOverride(
                feedID: feedID,
                enabled: contentOverride.enabled,
                titleField: contentOverride.titleField,
                bodyField: contentOverride.bodyField,
                authorField: contentOverride.authorField
            ))
        } else {
            try database.deleteContentOverride(forFeedID: feedID)
        }
        let defaults = UserDefaults.standard
        Self.set(displayStyle, forKey: Self.displayStyleKey(feedID: feedID), in: defaults)
        Self.set(openMode, forKey: Self.openModeKey(feedID: feedID), in: defaults)
        Self.set(articleSource, forKey: Self.articleSourceKey(feedID: feedID), in: defaults)
        let prereleasesKey = GitHubReleases.hidesPrereleasesKey(forFeedID: feedID)
        if hidesPrereleases {
            defaults.set(true, forKey: prereleasesKey)
        } else {
            defaults.removeObject(forKey: prereleasesKey)
        }
        let watchedKey = LetterboxdDialect.hidesWatchedKey(forFeedID: feedID)
        if hidesWatched {
            defaults.set(true, forKey: watchedKey)
        } else {
            defaults.removeObject(forKey: watchedKey)
        }
    }

    private static func set(_ value: String?, forKey key: String, in defaults: UserDefaults) {
        if let value {
            defaults.set(value, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }

    // MARK: - Content Override Encoding

    var encodedContentOverride: String {
        guard let contentOverride else { return "" }
        return [
            contentOverride.enabled ? "1" : "0",
            contentOverride.titleField.rawValue,
            contentOverride.bodyField.rawValue,
            contentOverride.authorField.rawValue
        ].joined(separator: ",")
    }

    static func decodedContentOverride(_ encoded: String?) -> ContentOverride? {
        let parts = (encoded ?? "").split(separator: ",").map(String.init)
        guard parts.count == 4 else { return nil }
        return ContentOverride(
            feedID: 0,
            enabled: parts[0] == "1",
            titleField: ContentOverrideField(rawValue: parts[1]) ?? .default,
            bodyField: ContentOverrideField(rawValue: parts[2]) ?? .default,
            authorField: ContentOverrideField(rawValue: parts[3]) ?? .default
        )
    }
}
