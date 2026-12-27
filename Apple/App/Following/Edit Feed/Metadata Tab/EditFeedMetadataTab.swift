import PhotosUI
import SwiftUI
import Hanami

struct EditFeedMetadataTab: View {

    @Environment(FeedManager.self) var feedManager
    @Binding var feed: Feed?
    let feedID: Int64

    @State var name: String = ""
    @State var url: String = ""
    @State var feedDescription: String = ""
    @State var iconURLInput: String = ""
    @State var useDefaultIcon: Bool = false
    @State var selectedPhoto: PhotosPickerItem?
    @State var customIconImage: PlatformImage?
    @State var currentIcon: PlatformImage?
    @State var hasRealIcon: Bool = false
    @State var isFetchingIcon = false
    @State var hasFetchedServiceIcon = false
    @State var showIconFetchError = false
    @State var selectedPetalRecipe: PetalRecipe?
    @State private var hasInitialized = false

    var body: some View {
        Group {
            if let feed {
                metadataList(for: feed)
            } else {
                Color.clear
            }
        }
        .onAppear { initializeStateIfNeeded() }
        .onDisappear { commitURL() }
        .task(id: feedID) {
            let icon = await loadCurrentIcon()
            currentIcon = icon
            hasRealIcon = icon != nil
        }
        .onChange(of: name) {
            commitNameAndIcon()
            refreshAcronymPreview()
        }
        .onChange(of: selectedPhoto) {
            Task {
                if let selectedPhoto,
                   let data = try? await selectedPhoto.loadTransferable(type: Data.self),
                   let image = PlatformImage(data: data) {
                    customIconImage = image
                    iconURLInput = ""
                    useDefaultIcon = false
                    commitNameAndIcon()
                }
            }
        }
        .alert(String(localized: "FeedEdit.IconFetchError", table: "Feeds"),
               isPresented: $showIconFetchError) {
            Button("Shared.OK", role: .cancel) { }
        }
        .sheet(item: $selectedPetalRecipe, onDismiss: {
            if let updatedFeed = feedManager.feedsByID[feedID] {
                name = updatedFeed.title
                url = updatedFeed.fetchURL
            }
        }, content: { recipe in
            if let feed {
                PetalBuilderView(mode: .edit(feed: feed, recipe: recipe))
                    .environment(feedManager)
            }
        })
    }

    @ViewBuilder
    private func metadataList(for feed: Feed) -> some View {
        Form {
            nameSection(for: feed)
            urlSection(for: feed)
            descriptionSection(for: feed)
            petalSection(for: feed)
            iconSection(for: feed)
        }
    }

    func initializeStateIfNeeded() {
        guard !hasInitialized, let feed else { return }
        hasInitialized = true
        name = feed.title
        url = feed.hasProviderSchemeURL ? feed.siteURL : feed.fetchURL
        feedDescription = feed.feedDescription
        let existingIconURL = feed.customIconURL
        iconURLInput = (existingIconURL == "photo" || existingIconURL == "none")
            ? "" : (existingIconURL ?? "")
        useDefaultIcon = existingIconURL == "none"
    }

    func refreshAcronymPreview() {
        guard hasInitialized, let feed else { return }
        guard !useDefaultIcon, customIconImage == nil else { return }
        guard !hasRealIcon else { return }
        let hasCustomIcon = (feed.customIconURL != nil && feed.customIconURL != "none")
            || !iconURLInput.isEmpty
        guard !hasCustomIcon else { return }
        let renderName = name.trimmingCharacters(in: .whitespaces).isEmpty ? feed.title : name
        if let image = InitialsAvatar.renderToImage(name: renderName) {
            currentIcon = image
        }
    }

    func commitDescription() {
        guard hasInitialized, let feed else { return }
        feedManager.updateFeedDescription(feed, description: feedDescription)
    }

    func commitNameAndIcon(includeAddress: Bool = false) {
        guard hasInitialized, let feed else { return }
        let trimmedName = name.trimmingCharacters(in: .whitespaces)
        let effectiveName = trimmedName.isEmpty ? feed.title : trimmedName
        let effectiveURL = includeAddress ? feed.editedURL(url) : feed.url
        let finalIconURL = computeFinalIconURL(for: feed)

        guard effectiveName != feed.title
                || effectiveURL != feed.url
                || finalIconURL != feed.customIconURL
                || customIconImage != nil else { return }

        feedManager.updateFeedDetails(feed, title: effectiveName, url: effectiveURL, customIconURL: finalIconURL)
        self.feed?.title = effectiveName
        self.feed?.url = effectiveURL
        self.feed?.customIconURL = finalIconURL
        if let customIconImage, !useDefaultIcon {
            Task {
                await Iconography.shared.setCustomIcon(customIconImage, feedID: feed.id)
                feedManager.notifyIconChange()
            }
        } else if (useDefaultIcon || hasFetchedServiceIcon && finalIconURL == nil)
            && feed.customIconURL != nil && feed.customIconURL != "none" {
            Task {
                await Iconography.shared.removeCustomIcon(feedID: feed.id)
                feedManager.notifyIconChange()
            }
        }
    }

    func commitURL() {
        guard hasInitialized, let feed, !feed.hasProviderSchemeURL, url != feed.fetchURL else { return }
        commitNameAndIcon(includeAddress: true)
        url = self.feed?.fetchURL ?? feed.fetchURL
    }

    private func computeFinalIconURL(for feed: Feed) -> String? {
        if useDefaultIcon { return "none" }
        if customIconImage != nil { return "photo" }
        if !iconURLInput.isEmpty { return iconURLInput }
        if hasFetchedServiceIcon { return nil }
        if feed.customIconURL == "photo" { return "photo" }
        return nil
    }
}
