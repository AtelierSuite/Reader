#if canImport(WidgetKit)
import WidgetKit
#endif

public extension FeedManager {

    func reloadWidgetTimelines() {
        guard !DatabaseManager.isRunningInAppExtension else { return }
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }
}
