import SwiftUI

struct HideReadContentPrompt: ViewModifier {
    let isVisible: () -> Bool
    let action: () -> Void

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                HideReadContentPromptInset(isVisible: isVisible, action: action)
            }
    }
}

/// Evaluates visibility in its own body so read-state changes redraw the prompt, not the page.
/// Marking read on scroll hides content as it scrolls away, so the prompt is not needed then.
private struct HideReadContentPromptInset: View {
    let isVisible: () -> Bool
    let action: () -> Void

    @AppStorage("Display.ScrollMarkAsRead") private var scrollMarkAsRead: Bool = false

    var body: some View {
        let isVisible = !scrollMarkAsRead && isVisible()
        ZStack {
            if isVisible {
                HideReadContentButton(action: action)
                    .padding(.top, 4)
                    .padding(.bottom, 8)
                    .transition(
                        .move(edge: .bottom)
                            .combined(with: .opacity)
                    )
            }
        }
        .frame(maxWidth: .infinity)
        .animation(.smooth.speed(2.0), value: isVisible)
    }
}

extension View {
    func hideReadContentPrompt(
        isVisible: @escaping () -> Bool,
        action: @escaping () -> Void
    ) -> some View {
        modifier(HideReadContentPrompt(isVisible: isVisible, action: action))
    }
}
