import Foundation

extension MailProvider: WebFeedProvider {

    public static func refresh(
        feed: Feed,
        on manager: FeedManager,
        options: FeedRefreshOptions
    ) async throws {
        #if canImport(Network)
        guard let target = MailFeedTarget(feedURL: feed.url) else { return }
        // A feed that was removed and added again keeps its URL, so it must not resume the old position.
        let position = feed.lastFetched == nil ? nil : MailAccountStore.shared.syncState(for: target)
        let snapshot = try await MailSyncCoordinator.shared.snapshot(
            accountID: target.accountID, covering: position
        )
        let items = snapshot.items(for: target, after: position)
        log("Mail", "fetched feed id=\(feed.id) items=\(items.count)")
        try await manager.storeProviderFeedContent(
            ProviderFeedContent(items: items),
            for: feed,
            options: options,
            logTag: "Mail"
        )
        await MailSyncCoordinator.shared.savePosition(from: snapshot, for: target)
        #endif
    }

    public nonisolated static func articleItem(
        from message: ParsedMIMEMessage,
        uid: UInt32,
        accountID: String,
        loadsRemoteImages: Bool,
        unwrapsTrackingLinks: Bool
    ) -> ArticleInsertItem {
        let rawHTML: String = {
            if let htmlBody = message.htmlBody, !htmlBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return htmlBody
            }
            if let plainText = message.plainTextBody, !plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return RSSParser.paragraphHTML(fromPlainText: plainText)
            }
            return ""
        }()

        let cleaned = NewsletterHTMLCleaner.clean(
            html: rawHTML,
            loadsRemoteImages: loadsRemoteImages,
            unwrapsTrackingLinks: unwrapsTrackingLinks
        )

        let fallbackID = message.messageID ?? "uid-\(uid)"
        let itemURL = cleaned.viewInBrowserURL
            ?? MailFeedTarget.messageItemURL(accountID: accountID, messageID: fallbackID)
        let title = message.subject.isEmpty
            ? (message.from?.name ?? message.from?.address ?? fallbackID)
            : message.subject
        let author = message.from?.name ?? message.from?.address

        return ArticleInsertItem(
            title: title,
            url: itemURL,
            data: ArticleInsertData(
                author: author,
                summary: cleaned.summary,
                content: cleaned.html.isEmpty ? nil : cleaned.html,
                imageURL: cleaned.leadImageURL,
                publishedDate: message.date
            )
        )
    }
}
