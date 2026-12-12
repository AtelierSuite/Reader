import SwiftUI

struct AddressScopePicker: View {

    let contextualScope: BrowserSearchScope
    let selectedScope: BrowserSearchScope
    let onSelect: (BrowserSearchScope) -> Void

    private var selection: Binding<BrowserSearchScope> {
        Binding(
            get: { selectedScope },
            set: { nextScope in
                if nextScope != selectedScope {
                    onSelect(nextScope)
                }
            }
        )
    }

    var body: some View {
        Picker(String(localized: "SearchScope.Label", table: "Browser"), selection: selection) {
            Text(BrowserSearchScope.everything.pickerLabel)
                .tag(BrowserSearchScope.everything)
            Text(contextualScope.pickerLabel)
                .tag(contextualScope)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}
