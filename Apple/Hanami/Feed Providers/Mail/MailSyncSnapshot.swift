import Foundation

nonisolated struct MailSyncSnapshot: Sendable {

    struct Message: Sendable {
        let uid: UInt32
        let item: ArticleInsertItem
    }

    let fetchedAt: Date
    let uidValidity: UInt32
    let isBackfill: Bool
    let lowestScannedUID: UInt32
    let highestScannedUID: UInt32
    let hasUnscannedMessages: Bool
    let messagesByTarget: [MailFeedTarget: [Message]]

    func covers(_ position: MailAccountSyncState?) -> Bool {
        guard let position, position.uidValidity == uidValidity else { return isBackfill }
        if hasUnscannedMessages, position.lastUID >= highestScannedUID { return false }
        return lowestScannedUID <= position.lastUID &+ 1
    }

    func items(for target: MailFeedTarget, after position: MailAccountSyncState?) -> [ArticleInsertItem] {
        let messages = messagesByTarget[target] ?? []
        guard let position, position.uidValidity == uidValidity else { return messages.map(\.item) }
        return messages.filter { $0.uid > position.lastUID }.map(\.item)
    }

    func position(advancing previous: MailAccountSyncState?) -> MailAccountSyncState {
        let previousUID = previous?.uidValidity == uidValidity ? previous?.lastUID ?? 0 : 0
        return MailAccountSyncState(uidValidity: uidValidity, lastUID: max(previousUID, highestScannedUID))
    }
}
