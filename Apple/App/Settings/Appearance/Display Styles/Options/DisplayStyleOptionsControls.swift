import SwiftUI
import Hanami

struct DisplayStyleOptionsControls: View {

    let style: FeedDisplayStyle

    var body: some View {
        if style.defaultTitleLines != nil {
            DisplayStyleTitleLinesPicker(style: style)
        }
    }
}
