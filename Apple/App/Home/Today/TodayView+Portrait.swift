import SwiftUI

/// Single-column Today layout with content sections beneath the greeting and weather.
extension TodayView {

    var portraitLayout: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                TodayGreetingView()
                    .padding(.horizontal)

                pinnedSection()
                    .padding(.top, isWeatherShowing ? 8 : 0)

                if isWeatherShowing {
                    sectionDivider
                }

                if !isEditing {
                    if !isWeatherShowing {
                        sectionDivider
                    }

                    TodayContentSectionsView()
                }

                TodayAttributionFooter()
            }
            .padding(.top, 8)
            .padding(.bottom, 24)
            .frame(maxWidth: HomeLayout.usesPadLayout ? HomeLayout.padTodayReadableWidth : nil)
            .frame(maxWidth: .infinity)
        }
        .refreshable {
            startRefreshWithoutBlocking()
        }
    }
}
