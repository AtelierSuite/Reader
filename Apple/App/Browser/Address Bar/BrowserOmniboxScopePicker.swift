import SwiftUI

struct BrowserOmniboxScopePicker: View {

    @Binding var scope: BrowserSearchScope
    let contextualScope: BrowserSearchScope

    var body: some View {
        Picker(String(localized: "SearchScope.Label", table: "Browser"), selection: $scope) {
            Text(BrowserSearchScope.everything.pickerLabel)
                .tag(BrowserSearchScope.everything)
            Text(contextualScope.pickerLabel)
                .tag(contextualScope)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }
}
