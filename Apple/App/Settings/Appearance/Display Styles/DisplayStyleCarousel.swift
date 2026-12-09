import SwiftUI
import Hanami

/// Every style a page can use, side by side, with the chosen one scrolled into view.
struct DisplayStyleCarousel: View {

    @Binding var selection: FeedDisplayStyle
    let styles: [FeedDisplayStyle]

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(styles, id: \.self) { style in
                        DisplayStyleOption(style: style, isSelected: style == selection) {
                            selection = style
                        }
                        .id(style)
                    }
                }
                .scrollTargetLayout()
                .padding(.vertical, 12)
            }
            .contentMargins(.horizontal, 12, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
            .onAppear {
                proxy.scrollTo(selection, anchor: .center)
            }
            .onChange(of: selection) { _, style in
                withAnimation(.smooth.speed(2.0)) {
                    proxy.scrollTo(style, anchor: .center)
                }
            }
        }
        .listRowInsets(EdgeInsets())
    }
}
