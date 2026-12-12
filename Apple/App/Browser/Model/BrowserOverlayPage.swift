import EnhancedNavigation
import SwiftUI

private struct BrowserOverlayPageReporterKey: EnvironmentKey {
    static let defaultValue: ((UUID, BrowserOverlayPage?) -> Void)? = nil
}

extension EnvironmentValues {
    var browserOverlayPageReporter: ((UUID, BrowserOverlayPage?) -> Void)? {
        get { self[BrowserOverlayPageReporterKey.self] }
        set { self[BrowserOverlayPageReporterKey.self] = newValue }
    }
}

private struct BrowserOverlayPageModifier<Item: Equatable>: ViewModifier {

    @Environment(\.browserOverlayPageReporter) private var reporter
    @State private var overlayID = UUID()
    @Binding var item: Item?
    let identity: (Item) -> BrowserPageIdentity

    func body(content: Content) -> some View {
        let currentIdentity = item.map(identity)
        content
            .onChange(of: currentIdentity, initial: true) { _, newIdentity in
                guard let newIdentity else {
                    reporter?(overlayID, nil)
                    return
                }
                reporter?(overlayID, BrowserOverlayPage(
                    id: overlayID,
                    identity: newIdentity,
                    dismiss: { item = nil }
                ))
            }
    }
}

extension View {
    /// Reports a page the enclosing view pushes by binding rather than by
    /// path. Applied next to the `navigationDestination(item:)` it describes.
    func browserOverlayPage<Item: Equatable>(
        item: Binding<Item?>,
        identity: @escaping (Item) -> BrowserPageIdentity
    ) -> some View {
        modifier(BrowserOverlayPageModifier(item: item, identity: identity))
    }
}
