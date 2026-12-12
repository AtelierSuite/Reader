import SwiftUI

extension View {

    func sheetSearchable(
        text: Binding<String>,
        prompt: String,
        isPresented: Bool = true
    ) -> some View {
        modifier(SheetSearchableModifier(text: text, prompt: prompt, isPresented: isPresented))
    }
}

private struct SheetSearchableModifier: ViewModifier {

    @Binding var text: String
    let prompt: String
    let isPresented: Bool

    func body(content: Content) -> some View {
        #if os(macOS)
        content
            .safeAreaInset(edge: .top, spacing: 0) {
                if isPresented {
                    VStack(spacing: 0) {
                        SheetSearchField(text: $text, prompt: prompt)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 8))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                        Divider()
                    }
                    .background(.background)
                }
            }
        #else
        if isPresented {
            content
                .searchable(
                    text: $text,
                    placement: .navigationBarDrawer(displayMode: .always),
                    prompt: Text(prompt)
                )
        } else {
            content
        }
        #endif
    }
}
