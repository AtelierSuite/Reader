import SwiftUI
import Hanami

struct BulkEditDisplayTab: View {

    let feedIDs: Set<Int64>
    var onApplied: () -> Void

    @Environment(FeedManager.self) private var feedManager
    @State private var displayEnabled: Bool = false
    @State private var selectedStyle: FeedDisplayStyle = .inbox

    var body: some View {
        Form {
            Section {
                Toggle(String(localized: "FeedList.BulkEdit.Display.Change", table: "Feeds"),
                       isOn: $displayEnabled)
            } header: {
                Text(String(localized: "DisplayStyle", table: "Articles"))
            } footer: {
                Text(String(
                    localized: "FeedList.BulkEdit.Display.Footer.\(feedIDs.count)",
                    table: "Feeds"
                ))
            }

            if displayEnabled {
                DisplayStylePicker(
                    displayStyle: $selectedStyle,
                    hasImages: true,
                    showTimeline: true,
                    showPodcast: true,
                    showCards: true,
                    showScroll: true,
                    showsStyleOptions: false
                )
            }

            Section {
                Button {
                    applyToAll()
                } label: {
                    Text(String(
                        localized: "FeedList.BulkEdit.Display.Apply.\(feedIDs.count)",
                        table: "Feeds"
                    ))
                }
                .disabled(feedIDs.isEmpty)
            }
        }
    }

    private func applyToAll() {
        for feedID in feedIDs {
            feedManager.setDisplayStyle(displayEnabled ? selectedStyle.rawValue : nil, forPageKey: String(feedID))
        }
        onApplied()
    }
}
