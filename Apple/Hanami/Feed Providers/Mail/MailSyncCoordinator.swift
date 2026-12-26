#if canImport(Network)
import Foundation

/// Shares one IMAP sync between newsletter feeds of the same account, while each feed keeps its own position.
actor MailSyncCoordinator {

    static let shared = MailSyncCoordinator()

    private static let coalesceWindow: TimeInterval = 30
    private static let initialBackfillLimit = 80
    private static let maxMessagesPerSync = 150

    private var inFlightTasks: [String: Task<MailSyncSnapshot, Error>] = [:]
    private var recentSnapshots: [String: MailSyncSnapshot] = [:]

    func snapshot(accountID: String, covering position: MailAccountSyncState?) async throws -> MailSyncSnapshot {
        while true {
            if let recent = recentSnapshots[accountID],
               Date().timeIntervalSince(recent.fetchedAt) < Self.coalesceWindow,
               recent.covers(position) {
                return recent
            }
            guard let existing = inFlightTasks[accountID] else { break }
            let shared = try await finish(existing, accountID: accountID)
            if shared.covers(position) { return shared }
        }

        let task = Task {
            try await Self.performSync(accountID: accountID, after: position)
        }
        inFlightTasks[accountID] = task
        return try await finish(task, accountID: accountID)
    }

    private func finish(
        _ task: Task<MailSyncSnapshot, Error>,
        accountID: String
    ) async throws -> MailSyncSnapshot {
        let result = await task.result
        if inFlightTasks[accountID] == task {
            inFlightTasks[accountID] = nil
            recentSnapshots[accountID] = try? result.get()
        }
        return try result.get()
    }

    func savePosition(from snapshot: MailSyncSnapshot, for target: MailFeedTarget) {
        let store = MailAccountStore.shared
        let position = snapshot.position(advancing: store.syncState(for: target))
        store.saveSyncState(position, for: target)
    }

    private static func performSync(
        accountID: String,
        after position: MailAccountSyncState?
    ) async throws -> MailSyncSnapshot {
        guard let credentials = MailAccountStore.shared.loadCredentials(forAccountID: accountID) else {
            throw IMAPClientError.authenticationFailed("")
        }
        let account = credentials.account
        let client = IMAPClient(host: account.host, port: account.port)
        defer { client.disconnect() }

        try await client.connect()
        try await client.login(username: account.username, password: credentials.password)
        let mailboxStatus = try await client.selectInboxReadOnly()

        let resumedPosition = position?.uidValidity == mailboxStatus.uidValidity ? position : nil
        let sinceUID = resumedPosition.map { $0.lastUID &+ 1 }
        let candidateUIDs = try await client.searchAllUIDs(sinceUID: sinceUID).sorted()
        let uidsToFetch = sinceUID == nil
            ? Array(candidateUIDs.suffix(initialBackfillLimit))
            : Array(candidateUIDs.prefix(maxMessagesPerSync))

        let messagesByTarget = uidsToFetch.isEmpty
            ? [:]
            : try await fetchNewsletters(uids: uidsToFetch, accountID: accountID, client: client)
        await client.logout()

        return MailSyncSnapshot(
            fetchedAt: Date(),
            uidValidity: mailboxStatus.uidValidity,
            isBackfill: sinceUID == nil,
            lowestScannedUID: sinceUID ?? uidsToFetch.first ?? 0,
            highestScannedUID: uidsToFetch.last ?? resumedPosition?.lastUID ?? 0,
            hasUnscannedMessages: sinceUID != nil && uidsToFetch.count < candidateUIDs.count,
            messagesByTarget: messagesByTarget
        )
    }

    private static func fetchNewsletters(
        uids: [UInt32],
        accountID: String,
        client: IMAPClient
    ) async throws -> [MailFeedTarget: [MailSyncSnapshot.Message]] {
        // Fetch headers first so we only download full bodies for newsletters.
        let newsletterUIDs = try await client.fetchHeaders(uids: uids).compactMap { entry -> UInt32? in
            MIMEMessageParser.parse(rawData: entry.rawData).isLikelyNewsletter ? entry.uid : nil
        }
        guard !newsletterUIDs.isEmpty else { return [:] }

        let loadsRemoteImages = MailProvider.loadsRemoteImages
        let unwrapsTrackingLinks = MailProvider.unwrapsTrackingLinks
        var messagesByTarget: [MailFeedTarget: [MailSyncSnapshot.Message]] = [:]
        for fetched in try await client.fetchRawMessages(uids: newsletterUIDs) {
            let parsed = MIMEMessageParser.parse(rawData: fetched.rawData)
            guard let target = MailFeedTarget.forMessage(parsed, accountID: accountID) else { continue }
            let item = MailProvider.articleItem(
                from: parsed,
                uid: fetched.uid,
                accountID: accountID,
                loadsRemoteImages: loadsRemoteImages,
                unwrapsTrackingLinks: unwrapsTrackingLinks
            )
            messagesByTarget[target, default: []].append(MailSyncSnapshot.Message(uid: fetched.uid, item: item))
        }
        return messagesByTarget
    }
}
#endif
