import SwiftUI
import Hanami

struct BrowsingSettingsView: View {

    @AppStorage("Display.ScrollMarkAsRead") private var scrollMarkAsRead: Bool = false
    @AppStorage(ContentOpenMode.storageKey) private var contentOpenMode: ContentOpenMode = .inAppViewer
    @AppStorage(HatenaBookmarkCommentsProvider.showCommentsEverywhereKey) private var showHatenaBookmarkComments: Bool = false

    var body: some View {
        List {
            Section {
                Toggle(String(localized: "ScrollMarkAsRead", table: "Settings"),
                       isOn: $scrollMarkAsRead)
            } header: {
                Text(String(localized: "Section.Scrolling", table: "Settings"))
            }

            Section {
                Picker(selection: $contentOpenMode) {
                    Text(String(localized: "LinkOpenMode.InAppViewer", table: "Settings"))
                        .tag(ContentOpenMode.inAppViewer)
                    Text(String(localized: "LinkOpenMode.Browser", table: "Settings"))
                        .tag(ContentOpenMode.browser)
                } label: {
                    Text(String(localized: "ContentOpenMode", table: "Settings"))
                }
                if contentOpenMode == .inAppViewer {
                    NavigationLink {
                        ExcludedSitesView()
                    } label: {
                        Text(String(localized: "ExcludedSites", table: "Settings"))
                    }
                }
            } footer: {
                Text(String(localized: "LinkOpenMode.Footer", table: "Settings"))
            }

            Section {
                Toggle(String(localized: "HatenaBookmarkComments", table: "Settings"),
                       isOn: $showHatenaBookmarkComments)
            } header: {
                Text(String(localized: "Section.Conversations", table: "Settings"))
            } footer: {
                Text(String(localized: "HatenaBookmarkComments.Footer", table: "Settings"))
            }
        }
        .settingsListStyle()
        .animation(.smooth.speed(2.0), value: contentOpenMode)
        .navigationTitle(String(localized: "Section.Browsing", table: "Settings"))
        .toolbarTitleDisplayMode(.inline)
    }
}
