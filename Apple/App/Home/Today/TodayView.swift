import SwiftUI
import Hanami

/// Top-level Today tab content: greeting, weather, bookmarks, and recently viewed.
struct TodayView<PinnedSection: View>: View {

    var isEditing: Bool = false
    @ViewBuilder let pinnedSection: () -> PinnedSection

    @Environment(FeedManager.self) var feedManager
    @Environment(TodayManager.self) var todayManager
    @Environment(\.verticalSizeClass) var verticalSizeClass
    @State var isWideWindow: Bool = false
    @AppStorage("Intelligence.ContentInsights.Enabled") var contentInsightsEnabled: Bool = false
    @AppStorage(TodayWeatherService.enabledKey) var isWeatherEnabled: Bool = true
    @Bindable var weatherService: TodayWeatherService = .shared

    var body: some View {
        Group {
            if isLandscapeLayout {
                landscapeLayout
            } else {
                portraitLayout
            }
        }
        .sakuraBackground()
        .onGeometryChange(for: Bool.self) { proxy in
            proxy.size.width > proxy.size.height && proxy.size.width >= 960
        } action: { isWide in
            isWideWindow = isWide
        }
        #if os(visionOS)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    startRefreshWithoutBlocking()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
            }
        }
        #endif
        .task(id: feedManager.dataAndRecentsRevision) {
            todayManager.loadIfStale(
                feedManager: feedManager,
                dataRevision: feedManager.dataAndRecentsRevision,
                loadEntities: contentInsightsEnabled
            )
        }
    }

    var isWeatherShowing: Bool {
        HomeLayout.showsTodayWeather
            && isWeatherEnabled
            && weatherService.lastError == nil
            && weatherService.weather != nil
    }

    var sectionDivider: some View {
        Divider()
            .todayHorizontalContentPadding()
    }
}
