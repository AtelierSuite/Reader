import Foundation
#if canImport(UserNotifications)
@preconcurrency import UserNotifications
#endif

public extension FeedManager {

    // MARK: - Badge

    static let badgeUpdateDebounceInterval: DispatchTimeInterval = .milliseconds(1000)

    /// Coalesces rapid badge requests (e.g. mark-read-on-scroll flushes)
    /// into one update so MainActor work doesn't pile up during scrolling.
    nonisolated func updateBadgeCount() {
        Task { @MainActor [weak self] in
            self?.scheduleBadgeUpdate()
        }
    }

    private func scheduleBadgeUpdate() {
        badgeUpdateWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            Task { await self?.performBadgeUpdate() }
        }
        badgeUpdateWorkItem = workItem
        DispatchQueue.main.asyncAfter(
            deadline: .now() + Self.badgeUpdateDebounceInterval,
            execute: workItem
        )
    }

    func performBadgeUpdate() async {
        badgeUpdateWorkItem?.cancel()
        badgeUpdateWorkItem = nil
        await NewContentNotifier.shared.removeDeliveredNotificationsForReadContent()
        #if canImport(UserNotifications)
        let mode = UserDefaults.standard.string(forKey: "Display.UnreadBadgeMode") ?? "none"
        let center = UNUserNotificationCenter.current()
        guard mode == "homeScreenOnly" else {
            try? await center.setBadgeCount(0)
            return
        }
        let count = totalUnreadCount()
        let settings = await center.notificationSettings()
        guard settings.badgeSetting == .enabled else { return }
        try? await center.setBadgeCount(count)
        #endif
    }

}
