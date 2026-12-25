import EnhancedNavigation
import SwiftUI
import FoundationModels
import Hanami
#if !os(visionOS)
@preconcurrency import Translation
#endif

struct ArticleDetailView: View {

    @Environment(FeedManager.self) var feedManager
    @Environment(\.openURL) var openURL
    @Environment(\.navigateToEphemeralArticle) var navigateToEphemeralArticle
    @Environment(\.navigateToFeed) var navigateToFeed
    @Environment(\.dynamicTypeSize) var dynamicTypeSize
    @Environment(\.currentFeedID) var currentFeedID
    let article: Article
    /// When non-nil, forces a specific text-extraction mode for ephemeral
    /// articles (those opened via `sakura://open`).
    let ephemeralTextMode: OpenArticleRequest.TextMode?
    /// When true, suppresses the standard toolbar and skips mark-as-read so the host
    /// (e.g. the feed-edit viewer preview) can supply its own toolbar.
    let previewMode: Bool
    /// When false, opening this view will not auto-mark the article as read.
    /// Used by the Cards style where swipe is the canonical read trigger.
    let marksReadOnAppear: Bool
    @State var icon: UIImage?
    @State var feedName: String?
    @State var acronymIcon: UIImage?
    @State var skipIconInset = false
    @State var isVideoFeed = false
    @State var extractedText: String?
    @State var isExtracting = false
    @State var extractedAuthor: String?
    @State var extractedPublishedDate: Date?
    @State var extractedLeadImageURL: String?
    @State var extractedPageTitle: String?
    @State var isPaywalled = false
    @State var isChallenged = false
    @State var showingChallengeVerification = false
    @State var translatedText: String?
    @State var translatedTitle: String?
    @State var translatedSummary: String?
    @State var isTranslating = false
    #if !os(visionOS)
    @State var translationController = TranslationBannerController()
    #endif
    @State var showingTranslation = false
    @State var hasCachedTranslation = false
    @State var summarizedText: String?
    @State var isSummarizing = false
    @State var hasCachedSummary = false
    @State var showingSummary = false
    @State var isBookmarked = false
    @Environment(\.browserPageProgressReporter) var browserPageProgressReporter
    @Environment(\.browserPageTitleReporter) var browserPageTitleReporter
    @State var summarizationError: String?
    @State var showYouTubeSafari = false
    @State var linkedArticleURL: URL?
    @State var arXivPDFReference: ArXivPDFReference?
    @State var imageViewerURL: URL?
    @State var inAppLinkURL: URL?
    @State var inAppLinkTitle: String?
    @Namespace private var imageViewerNamespace
    @AppStorage(ArticleWidthStyle.storageKey) var articleWidthStyle: ArticleWidthStyle = .default
    @AppStorage("Intelligence.ContentInsights.Enabled") var contentInsightsEnabled: Bool = false
    @State var similarArticles: [SimilarArticleItem] = []
    @State var articleTopics: [String] = []
    @State var articlePeople: [String] = []
    @State var isLoadingInsights: Bool = false
    @State var conversationComments: [Comment] = []
    @State var conversationURL: URL?
    @State var isLoadingConversation: Bool = false
    @State private var loadedMetadataKey: String?

    private var metadataKey: String { "\(article.id)|\(article.url)" }

    init(
        article: Article,
        ephemeralTextMode: OpenArticleRequest.TextMode? = nil,
        previewMode: Bool = false,
        marksReadOnAppear: Bool = true
    ) {
        self.article = article
        self.ephemeralTextMode = ephemeralTextMode
        self.previewMode = previewMode
        self.marksReadOnAppear = marksReadOnAppear
    }

    /// Hoisted out of the body: inline, a wrong text style is reported as
    /// the whole expression timing out rather than as an unknown case.
    private static func titleFont(for _: DynamicTypeSize) -> UIFont {
        .preferredFont(forTextStyle: .title1).bold()
    }

    private var showsPortraitPosterHeader: Bool {
        guard !article.isEphemeral, article.imageURL != nil else { return false }
        let feed = feedManager.feed(forArticle: article)
        return article.usesPortraitPosterLayout
            || feed?.isLetterboxdFeed == true
            || ImageAspectRatioCache.shared.isPortrait(urlString: article.imageURL)
            || ImageAspectRatioCache.shared.isConsistentlyPortrait(feedID: article.feedID)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if showsPortraitPosterHeader, let imageURL = article.imageURL, let posterURL = URL(string: imageURL) {
                    PortraitPosterHeaderView(
                        article: article,
                        displayTitle: displayTitle,
                        posterURL: posterURL,
                        namespace: imageViewerNamespace,
                        onTapPoster: { imageViewerURL = $0 }
                    ) {
                        articleSubtitleRow
                    }
                } else {
                    if InlineImageMarkup.containsInlineImages(displayTitle) {
                        InlineImageText(
                            text: displayTitle,
                            lineHeight: ArticleDetailView.titleFont(for: dynamicTypeSize).lineHeight,
                            isMarkdownStripped: true
                        )
                        .font(.title.bold())
                        .id(showingTranslation ? translatedTitle : nil)
                        .transition(.blurReplace)
                    } else {
                        SelectableText(
                            displayTitle,
                            font: ArticleDetailView.titleFont(for: dynamicTypeSize),
                            textColor: .label
                        )
                        .id(showingTranslation ? translatedTitle : nil)
                        .transition(.blurReplace)
                    }

                    if !article.isEphemeral {
                        articleSubtitleRow
                    } else if article.isXPostURL {
                        ephemeralXMetadataRow
                    } else {
                        ephemeralLinkMetadataRow
                    }
                }

            }
            .animation(.smooth.speed(2.0), value: translatedTitle)
            .padding([.horizontal, .top])
            .articleColumnWidth(style: articleWidthStyle)

            Divider()
                .padding(.horizontal)
                .padding(.vertical, 4)
                .articleColumnWidth(style: articleWidthStyle)

            // Lazy so a long article's blocks (and their image loads) start
            // as they approach the viewport rather than all at once on open.
            LazyVStack(alignment: .leading, spacing: 16) {
                if !showsPortraitPosterHeader, !fullTextHasImages, !article.isXPostURL, !article.isInstagramPostURL,
                   let imageURL = article.imageURL ?? extractedLeadImageURL,
                   let url = URL(string: imageURL) {
                    ImageBlockView(url: url, namespace: imageViewerNamespace) {
                        imageViewerURL = url
                    }
                }

                if isExtracting {
                    ProgressView()
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 8)
                        .transition(.blurReplace)
                } else if let text = displayText {
                    if showingSummary && summarizedText != nil {
                        Text(String(localized: "AppleIntelligence.VerifyImportantInformation", table: "Settings"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    ContentBlockStack(
                        text: text,
                        imageNamespace: imageViewerNamespace,
                        onImageTap: { url in imageViewerURL = url },
                        onLinkTap: { url in handleLinkTap(url) }
                    )
                    .id("\(showingSummary)-\(showingTranslation)")
                    .transition(.blurReplace)
                }
            }
            .animation(.smooth.speed(2.0), value: isExtracting)
            .animation(.smooth.speed(2.0), value: showingSummary)
            .animation(.smooth.speed(2.0), value: showingTranslation)
            .animation(.smooth.speed(2.0), value: translatedText)
            .padding([.horizontal, .bottom])
            .articleColumnWidth(style: articleWidthStyle)

            conversationsSection
                .articleColumnWidth(style: articleWidthStyle)

            insightsSection
                .articleColumnWidth(style: articleWidthStyle)
        }
        .refreshable {
            await refreshArticleContent()
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 8) {
                #if !os(visionOS)
                if translationController.shouldShowBanner(
                    isTranslating: isTranslating,
                    showingTranslation: showingTranslation
                ) {
                    TranslationBannerView(
                        controller: translationController,
                        isTranslating: isTranslating,
                        onSelectSource: { selectTranslationSourceLanguage($0) },
                        onSelectTarget: { selectTranslationTargetLanguage($0) },
                        onRetry: { triggerTranslation() },
                        onShowOriginal: { dismissTranslation() }
                    )
                    .padding(.horizontal)
                    .padding(.top)
                    .padding(.bottom, isInsecureArticle || isPaywalled || isChallenged ? 0 : 16)
                    .transition(.blurReplace)
                }
                #endif
                if isInsecureArticle {
                    InsecureBannerView(articleURL: article.url)
                        .padding()
                } else if isPaywalled {
                    PaywallBannerView(articleURL: article.url)
                        .padding()
                        .animation(.smooth.speed(2.0), value: isPaywalled)
                } else if isChallenged {
                    BotChallengeBannerView {
                        showingChallengeVerification = true
                    }
                    .padding()
                }
            }
            .animation(.smooth.speed(2.0), value: showingTranslation)
            .animation(.smooth.speed(2.0), value: isTranslating)
            #if !os(visionOS)
            .animation(.smooth.speed(2.0), value: translationController.isPresented)
            #endif
        }
        .sakuraBackground()
        .navigationTitle(displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            reportBrowserProgress()
            reportBrowserTitle()
        }
        .onChange(of: isTranslating) { reportBrowserProgress() }
        .onChange(of: isSummarizing) { reportBrowserProgress() }
        .onChange(of: isExtracting) { reportBrowserProgress() }
        .onChange(of: resolvedBrowserTitle) { reportBrowserTitle() }
        .tabOmniboxAccessory(isEnabled: showsBrowserArticleMenu) {
            browserArticleMenu
        }
        .toolbar {
            articleToolbar
        }
        .task(id: metadataKey) {
            guard !isInsecureArticle, loadedMetadataKey != metadataKey else { return }
            loadedMetadataKey = nil
            await loadArticleMetadata()
            guard !Task.isCancelled else { return }
            loadedMetadataKey = metadataKey
        }
        .alert(String(localized: "Article.Summarize.Error", table: "Articles"), isPresented: Binding(
            get: { summarizationError != nil },
            set: { if !$0 { summarizationError = nil } }
        )) {
        } message: {
            if let summarizationError {
                Text(summarizationError)
            }
        }
        .navigationDestination(item: $arXivPDFReference) { reference in
            ArXivPDFViewerView(url: reference.url, title: reference.title)
        }
        .browserOverlayPage(item: $arXivPDFReference) { reference in
            BrowserPageIdentity(title: reference.title, symbolName: "doc.richtext")
        }
        .sheet(isPresented: $showingChallengeVerification) {
            if let url = URL(string: article.url) {
                BotChallengeVerificationView(url: url) {
                    Task { await extractArticleContent() }
                }
            }
        }
        .sheet(isPresented: $showYouTubeSafari) {
            if let url = URL(string: article.url) {
                SafariView(url: url)
                    .ignoresSafeArea()
            }
        }
        .navigationDestination(item: $imageViewerURL) { url in
            ImageViewerView(url: url)
                .navigationTransition(.zoom(sourceID: url, in: imageViewerNamespace))
        }
        .browserOverlayPage(item: $imageViewerURL) { url in
            BrowserPageIdentity(
                title: String(localized: "Overlay.Image", table: "Browser"),
                subtitle: url.host,
                symbolName: "photo"
            )
        }
        .onChange(of: inAppLinkURL) { inAppLinkTitle = nil }
        .browserOverlayPage(item: $inAppLinkURL) { url in
            BrowserPageIdentity(
                title: inAppLinkTitle ?? url.host ?? url.absoluteString,
                subtitle: inAppLinkTitle != nil ? url.host : nil,
                contentTitle: inAppLinkTitle,
                symbolName: "doc.text",
                siteURL: url.absoluteString
            )
        }
        .navigationDestination(item: $inAppLinkURL) { url in
            ArticleDestinationView(
                article: Article.ephemeral(url: url.absoluteString, title: url.absoluteString),
                overrideMode: .viewer,
                overrideTextMode: .auto
            )
            .environment(\.browserPageTitleReporter) { title in
                inAppLinkTitle = title
            }
        }
        #if !os(visionOS)
        .translationTask(translationController.configuration) { session in
            await handleTranslation(session: session)
        }
        #endif
    }
}
