import SwiftUI

/// End-of-list spinner shown while older content remains. Appearing also
/// loads the next batch, as a fallback for scrolls that outrun the prefetch.
struct LoadMoreFooter: View {

    let action: () -> Void

    var body: some View {
        ProgressView()
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .onAppear(perform: action)
    }
}
