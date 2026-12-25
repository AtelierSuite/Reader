import SwiftUI
import Hanami

struct EditFeedContentTab: View {

    @Environment(FeedManager.self) var feedManager
    @Binding var feed: Feed?
    let feedID: Int64

    @State var openMode: FeedOpenMode = .inAppViewer
    @State var articleSource: ArticleSource = .automatic
    @State var hidesPrereleases = false
    @State var hidesWatched = false

    @State var overridesEnabled: Bool = false
    @State var titleField: ContentOverrideField = .default
    @State var bodyField: ContentOverrideField = .default
    @State var authorField: ContentOverrideField = .default

    @State var lastOverride: ContentOverride?
    @State var hasInitialized = false

    var body: some View {
        Group {
            if let feed {
                contentList(for: feed)
            } else {
                Color.clear
            }
        }
        .disabled(!hasInitialized)
        .task { await initializeStateIfNeeded() }
        .onChange(of: openMode) { _, newValue in
            feedManager.setFeedSetting(
                newValue.rawValue, forKey: FeedSyncedSettings.openModeKey(feedID: feedID), feedID: feedID
            )
        }
        .onChange(of: articleSource) { _, newValue in
            feedManager.setFeedSetting(
                newValue == .automatic ? nil : newValue.rawValue,
                forKey: FeedSyncedSettings.articleSourceKey(feedID: feedID), feedID: feedID
            )
        }
        .onChange(of: hidesPrereleases) { _, newValue in
            feedManager.setFeedSetting(
                newValue ? true : nil, forKey: GitHubReleases.hidesPrereleasesKey(forFeedID: feedID), feedID: feedID
            )
        }
        .onChange(of: hidesWatched) { _, newValue in
            feedManager.setFeedSetting(
                newValue ? true : nil, forKey: LetterboxdDialect.hidesWatchedKey(forFeedID: feedID), feedID: feedID
            )
        }
        .onChange(of: overridesEnabled) { _, _ in commitOverrideIfNeeded() }
        .onChange(of: titleField) { _, _ in commitOverrideIfNeeded() }
        .onChange(of: bodyField) { _, _ in commitOverrideIfNeeded() }
        .onChange(of: authorField) { _, _ in commitOverrideIfNeeded() }
    }

    @ViewBuilder
    private func contentList(for feed: Feed) -> some View {
        Form {
            if feed.isXFeed {
                viewerSection(for: feed)
            } else if !feed.isInstagramFeed && !feed.isYouTubePlaylistFeed {
                viewerSection(for: feed)
                if GitHubReleases.isReleasesFeedURL(feed.fetchURL) {
                    Section {
                        Toggle(String(localized: "FeedEditSheet.Content.HidePrereleases", table: "Feeds"),
                               isOn: $hidesPrereleases)
                    } header: {
                        Text(verbatim: "GitHub")
                    }
                }
                if LetterboxdDialect.isFeedURL(feed.fetchURL) {
                    Section {
                        Toggle(String(localized: "FeedEditSheet.Content.HideWatched", table: "Feeds"),
                               isOn: $hidesWatched)
                    } header: {
                        Text(verbatim: "Letterboxd")
                    }
                }
                overridesSection(for: feed)
            } else {
                Section {
                    Text(String(localized: "FeedEditSheet.Content.NotApplicable", table: "Feeds"))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    var pendingOverride: ContentOverride {
        ContentOverride(
            feedID: feedID,
            enabled: overridesEnabled,
            titleField: titleField,
            bodyField: bodyField,
            authorField: authorField
        )
    }
}
