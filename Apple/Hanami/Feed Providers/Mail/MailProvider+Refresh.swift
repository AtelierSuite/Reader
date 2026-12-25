import Foundation

extension MailProvider: WebFeedProvider {

    public static func refresh(
        feed: Feed,
        on manager: FeedManager,
        options: FeedRefreshOptions
    ) async throws {
        #if canImport(Network)
        guard let target = MailFeedTarget(feedURL: feed.url) else { return }
        let items = try await MailSyncCoordinator.shared.articleItems(for: target, feed: feed)
        log("Mail", "fetched feed id=\(feed.id) items=\(items.count)")
        try await manager.storeProviderFeedContent(
            ProviderFeedContent(items: items),
            for: feed,
            options: options,
            logTag: "Mail"
        )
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

#if canImport(Network)
/// Coalesces IMAP syncs per mailbox account so refreshing many newsletter feeds from the same
/// account opens a single TLS connection and fetches only UIDs newer than the stored sync cursor.
actor MailSyncCoordinator {

    static let shared = MailSyncCoordinator()

    private struct SyncSnapshot {
        let fetchedAt: Date
        let messagesByTarget: [MailFeedTarget: [ArticleInsertItem]]
    }

    private static let coalesceWindow: TimeInterval = 30
    private static let initialBackfillLimit = 80
    private static let maxMessagesPerSync = 150

    private var inFlightTasks: [String: Task<SyncSnapshot, Error>] = [:]
    private var recentSnapshots: [String: SyncSnapshot] = [:]

    func articleItems(for target: MailFeedTarget, feed: Feed) async throws -> [ArticleInsertItem] {
        let accountID = target.accountID
        if let snapshot = recentSnapshots[accountID],
           Date().timeIntervalSince(snapshot.fetchedAt) < Self.coalesceWindow {
            return snapshot.messagesByTarget[target] ?? []
        }

        let task: Task<SyncSnapshot, Error>
        if let existing = inFlightTasks[accountID] {
            task = existing
        } else {
            let newTask = Task {
                try await Self.performIncrementalSync(accountID: accountID)
            }
            inFlightTasks[accountID] = newTask
            task = newTask
        }

        defer {
            inFlightTasks[accountID] = nil
        }
        let snapshot = try await task.value
        recentSnapshots[accountID] = snapshot
        return snapshot.messagesByTarget[target] ?? []
    }

    private static func performIncrementalSync(accountID: String) async throws -> SyncSnapshot {
        guard let credentials = MailAccountStore.shared.loadCredentials(forAccountID: accountID) else {
            throw IMAPClientError.authenticationFailed("")
        }
        let account = credentials.account
        let client = IMAPClient(host: account.host, port: account.port)
        defer { client.disconnect() }

        try await client.connect()
        try await client.login(username: account.username, password: credentials.password)
        let mailboxStatus = try await client.selectInboxReadOnly()

        let previousState = MailAccountStore.shared.syncState(forAccountID: accountID)
        let sinceUID: UInt32?
        if let previousState, previousState.uidValidity == mailboxStatus.uidValidity, previousState.lastUID > 0 {
            sinceUID = previousState.lastUID &+ 1
        } else {
            sinceUID = nil
        }

        let candidateUIDs = try await client.searchAllUIDs(sinceUID: sinceUID)
        let uidsToFetch: [UInt32]
        if sinceUID == nil {
            uidsToFetch = Array(candidateUIDs.suffix(initialBackfillLimit))
        } else {
            uidsToFetch = Array(candidateUIDs.suffix(maxMessagesPerSync))
        }

        guard !uidsToFetch.isEmpty else {
            if let maxUID = candidateUIDs.max() {
                MailAccountStore.shared.saveSyncState(
                    MailAccountSyncState(uidValidity: mailboxStatus.uidValidity, lastUID: maxUID),
                    forAccountID: accountID
                )
            }
            await client.logout()
            return SyncSnapshot(fetchedAt: Date(), messagesByTarget: [:])
        }

        // Fetch headers first so we only download full bodies for newsletters.
        let headerMessages = try await client.fetchHeaders(uids: uidsToFetch)
        let newsletterUIDs = headerMessages.compactMap { entry -> UInt32? in
            let parsed = MIMEMessageParser.parse(rawData: entry.rawData)
            return parsed.isLikelyNewsletter ? entry.uid : nil
        }

        let rawMessages = newsletterUIDs.isEmpty ? [] : try await client.fetchRawMessages(uids: newsletterUIDs)
        await client.logout()

        let loadsRemoteImages = MailProvider.loadsRemoteImages
        let unwrapsTrackingLinks = MailProvider.unwrapsTrackingLinks
        var messagesByTarget: [MailFeedTarget: [ArticleInsertItem]] = [:]

        for fetched in rawMessages {
            let parsed = MIMEMessageParser.parse(rawData: fetched.rawData)
            guard let target = MailFeedTarget.forMessage(parsed, accountID: accountID) else { continue }
            let item = MailProvider.articleItem(
                from: parsed,
                uid: fetched.uid,
                accountID: accountID,
                loadsRemoteImages: loadsRemoteImages,
                unwrapsTrackingLinks: unwrapsTrackingLinks
            )
            messagesByTarget[target, default: []].append(item)
        }

        if let highestUID = uidsToFetch.max() {
            let storedLastUID = (previousState?.uidValidity == mailboxStatus.uidValidity)
                ? max(previousState?.lastUID ?? 0, highestUID)
                : highestUID
            MailAccountStore.shared.saveSyncState(
                MailAccountSyncState(uidValidity: mailboxStatus.uidValidity, lastUID: storedLastUID),
                forAccountID: accountID
            )
        }

        return SyncSnapshot(fetchedAt: Date(), messagesByTarget: messagesByTarget)
    }
}
#endif
