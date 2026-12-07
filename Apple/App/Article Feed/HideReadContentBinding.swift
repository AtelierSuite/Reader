import SwiftUI
import Hanami

extension FeedManager {

    func hideReadContentBinding(onPage pageKey: String) -> Binding<Bool>? {
        Binding(
            get: { self.hidesReadContent(onPage: pageKey) },
            set: { self.setHidesReadContent($0, onPage: pageKey) }
        )
    }
}
