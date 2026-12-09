import SwiftUI
import Hanami

/// A content list's own actions: the display style, and marking everything
/// read when the page offers it.
struct BrowserPageDisplayMenu: View {

    let options: BrowserDisplayStyleOptions
    var markAllRead: (() -> Void)?
    var hideReadContent: Binding<Bool>?
    @State private var isChangingStyle = false

    var body: some View {
        Menu {
            ChangeViewStyleButton(style: options.displayStyle.wrappedValue, isPresented: $isChangingStyle)
            if markAllRead != nil || hideReadContent != nil {
                Section {
                    if let hideReadContent {
                        HideReadContentToggle(isOn: hideReadContent)
                    }
                    if let markAllRead {
                        Button {
                            Task { @MainActor in markAllRead() }
                        } label: {
                            Label(String(localized: "MarkAllRead", table: "Articles"),
                                  systemImage: "envelope.open")
                        }
                    }
                }
            }
        } label: {
            BrowserOmniboxMenuLabel(title: String(localized: "Tabs.More"), systemImage: "ellipsis")
        }
        .menuOrder(.fixed)
        .sheet(isPresented: $isChangingStyle) {
            DisplayStyleSheet(options: options)
        }
    }
}
