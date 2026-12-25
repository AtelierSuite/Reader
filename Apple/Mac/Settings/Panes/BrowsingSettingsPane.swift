import Hanami
import SwiftUI

struct BrowsingSettingsPane: View {

    @AppStorage("Display.ScrollMarkAsRead") private var scrollMarkAsRead = false
    @AppStorage(ContentOpenMode.storageKey) private var contentOpenMode: ContentOpenMode = .inAppViewer
    @State private var isEditingExcludedSites = false
    @AppStorage(UnreadBadgeMode.storageKey) private var unreadBadgeMode: UnreadBadgeMode = .none
    @AppStorage(HatenaBookmarkCommentsProvider.showCommentsEverywhereKey) private var showHatenaBookmarkComments = false

    private var showsDockBadge: Binding<Bool> {
        Binding {
            unreadBadgeMode == .homeScreenOnly
        } set: { isOn in
            unreadBadgeMode = isOn ? .homeScreenOnly : .none
        }
    }

    var body: some View {
        SettingsForm {
            Group {
                LabeledContent(SettingsText.settings("UnreadBadgeMode")) {
                    Toggle(String(localized: "Settings.DockBadge", table: "Mac"), isOn: showsDockBadge)
                }
            }
            SettingsGroupSpacer()
            Group {
                LabeledContent(SettingsText.settings("Section.Scrolling")) {
                    Toggle(SettingsText.settings("ScrollMarkAsRead"), isOn: $scrollMarkAsRead)
                }
            }
            SettingsGroupSpacer()
            Group {
                SettingsPicker(SettingsText.settings("ContentOpenMode"), selection: $contentOpenMode) {
                    Text(SettingsText.settings("LinkOpenMode.InAppViewer")).tag(ContentOpenMode.inAppViewer)
                    Text(SettingsText.settings("LinkOpenMode.Browser")).tag(ContentOpenMode.browser)
                }
                LabeledContent(SettingsText.settings("ExcludedSites")) {
                    Button(SettingsText.settings("ExcludedSites.Edit") + "…") {
                        isEditingExcludedSites = true
                    }
                }
                .disabled(contentOpenMode == .browser)
                LabeledContent {
                    SettingsNote(text: SettingsText.settings("LinkOpenMode.Footer"))
                } label: {
                    Text(verbatim: "")
                }
            }
            SettingsGroupSpacer()
            Group {
                LabeledContent(SettingsText.settings("Section.Conversations")) {
                    Toggle(SettingsText.settings("HatenaBookmarkComments"), isOn: $showHatenaBookmarkComments)
                }
                LabeledContent {
                    SettingsNote(text: SettingsText.settings("HatenaBookmarkComments.Footer"))
                } label: {
                    Text(verbatim: "")
                }
            }
        }
        .sheet(isPresented: $isEditingExcludedSites) {
            ExcludedSitesSheet()
        }
    }
}
