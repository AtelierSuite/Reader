import SwiftUI
import Hanami

/// The display style editor for the page it was opened from.
struct DisplayStyleSheet: View {

    @Environment(\.dismiss) private var dismiss
    let options: BrowserDisplayStyleOptions

    var body: some View {
        NavigationStack {
            DisplayStyleEditor(options: options)
                .navigationTitle(options.pageTitle)
                .toolbarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(String(localized: "Shared.Done")) {
                            dismiss()
                        }
                    }
                }
        }
    }
}

struct ChangeViewStyleButton: View {

    let style: FeedDisplayStyle
    @Binding var isPresented: Bool

    var body: some View {
        Button {
            isPresented = true
        } label: {
            Label(String(localized: "ChangeViewStyle", table: "Articles"), systemImage: style.symbol)
        }
    }
}
