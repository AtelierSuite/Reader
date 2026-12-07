import SwiftUI
import Hanami

struct BrowsingSettingsView: View {

    @AppStorage("Display.ScrollMarkAsRead") private var scrollMarkAsRead: Bool = false
    @AppStorage(ContentOpenMode.storageKey) private var contentOpenMode: ContentOpenMode = .inAppViewer
    @AppStorage(DoomscrollingMode.storageKey) private var doomscrollingMode: Bool = false

    private var scrollMarkAsReadBinding: Binding<Bool> {
        Binding(
            get: { doomscrollingMode ? false : scrollMarkAsRead },
            set: { newValue in
                guard !doomscrollingMode else { return }
                scrollMarkAsRead = newValue
            }
        )
    }

    var body: some View {
        List {
            Section {
                Toggle(String(localized: "ScrollMarkAsRead", table: "Settings"),
                       isOn: scrollMarkAsReadBinding)
                    .disabled(doomscrollingMode)
            } header: {
                Text(String(localized: "Section.Scrolling", table: "Settings"))
            }

            Section {
                Toggle(String(localized: "Doomscrolling.Enable", table: "Settings"),
                       isOn: Binding(
                            get: { doomscrollingMode },
                            set: { newValue in
                                withAnimation(.smooth.speed(2.0)) {
                                    doomscrollingMode = newValue
                                }
                            }
                       ))
                    .tint(.red)
            } header: {
                Text(String(localized: "Section.Doomscrolling", table: "Settings"))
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
        }
        .settingsListStyle()
        .animation(.smooth.speed(2.0), value: contentOpenMode)
        .navigationTitle(String(localized: "Section.Browsing", table: "Settings"))
        .toolbarTitleDisplayMode(.inline)
    }
}
