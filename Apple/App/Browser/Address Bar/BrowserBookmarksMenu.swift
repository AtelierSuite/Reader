import SwiftUI
import Hanami

/// The Bookmarks page's actions, in the bottom bar slot the article viewer
/// uses for its own ellipsis menu.
struct BrowserBookmarksMenu: View {

    let actions: BrowserBookmarksActions
    @State private var isChangingStyle = false

    var body: some View {
        Menu {
            Button(action: actions.createFolder) {
                Label(String(localized: "Folders.New", table: "Articles"),
                      systemImage: "folder.badge.plus")
            }

            if let export = actions.export {
                Button(action: export) {
                    Label(String(localized: "BookmarksExport.Title", table: "Articles"),
                          systemImage: "square.and.arrow.up")
                }
            }

            Section {
                BookmarkScopeMenu(scope: actions.scope)
            }

            if actions.export != nil {
                Section {
                    BookmarkSortMenu(sortOrder: actions.sortOrder)
                }
                Section {
                    ChangeViewStyleButton(
                        style: actions.displayStyleOptions.displayStyle.wrappedValue,
                        isPresented: $isChangingStyle
                    )
                }
            }

            if let removeReadBookmarks = actions.removeReadBookmarks {
                Section {
                    Button(role: .destructive, action: removeReadBookmarks) {
                        Label(String(localized: "Bookmarks.DeleteAllRead", table: "Articles"),
                              systemImage: "bookmark.slash")
                    }
                }
            }
        } label: {
            BrowserOmniboxMenuLabel(title: String(localized: "Tabs.More"), systemImage: "ellipsis")
        }
        .menuActionDismissBehavior(.disabled)
        .menuOrder(.fixed)
        .sheet(isPresented: $isChangingStyle) {
            DisplayStyleSheet(options: actions.displayStyleOptions)
        }
    }
}
