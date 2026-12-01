import UIKit

@MainActor
final class ScreenWakeCoordinator {

    enum Reason: Hashable {
        case podcastWork
        case transcriptFollowAlong
        case cleanup
        case backup
        case restore
    }

    static let shared = ScreenWakeCoordinator()

    private var reasons: Set<Reason> = []
    private var observers: [NSObjectProtocol] = []

    private init() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                UIApplication.shared.isIdleTimerDisabled = false
            }
        })
        observers.append(center.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                ScreenWakeCoordinator.shared.apply()
            }
        })
    }

    func hold(_ reason: Reason) {
        reasons.insert(reason)
        apply()
    }

    func release(_ reason: Reason) {
        reasons.remove(reason)
        apply()
    }

    func setHeld(_ isHeld: Bool, for reason: Reason) {
        if isHeld {
            hold(reason)
        } else {
            release(reason)
        }
    }

    private func apply() {
        let shouldStayAwake = !reasons.isEmpty
        guard UIApplication.shared.isIdleTimerDisabled != shouldStayAwake else { return }
        UIApplication.shared.isIdleTimerDisabled = shouldStayAwake
    }
}
